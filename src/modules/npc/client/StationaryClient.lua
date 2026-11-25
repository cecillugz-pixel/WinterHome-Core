if isServer() then return end
local N=require "MewrenBandit/API"
local Anchor=require "MewrenBandit/StationaryAnchor"
local Identity=require "MewrenBandit/SavedCarrier"
N.Client=N.Client or {entries={},bodies={},grants={},retiredCarriers={},retiredLegacy={}}
local C=N.Client
require "MewrenBandit/Nameplates"
local reasonKeys={live="IGUI_MewrenNPC_UI_003",placement_saved="IGUI_MewrenNPC_UI_001",
    removed="IGUI_MewrenNPC_UI_002",too_far="IGUI_MewrenNPC_UI_006",admin_required="IGUI_MewrenNPC_UI_011",
    invalid_test_position="IGUI_MewrenNPC_UI_012",service_error="IGUI_MewrenNPC_UI_013",
    waiting_for_loaded_area="IGUI_MewrenNPC_UI_005",npc_limit="IGUI_MewrenBandit_Limit",
    updated="IGUI_MewrenBandit_Updated",invalid_name="IGUI_MewrenBandit_InvalidName",invalid_actions="IGUI_MewrenBandit_InvalidActions",
    empty_outfit="IGUI_MewrenBandit_EmptyOutfit",invalid_outfit="IGUI_MewrenBandit_InvalidOutfit",
    invalid_story_key="IGUI_MewrenBandit_StoryMissing",invalid_npc_key="IGUI_MewrenBandit_InvalidNPCKey",npc_key_locked="IGUI_MewrenBandit_NPCKeyLocked",
    duplicate_npc_key="IGUI_MewrenBandit_DuplicateNPCKey",story_missing="IGUI_MewrenBandit_StoryMissing",
    edit_conflict="IGUI_MewrenBandit_EditConflict",not_found="IGUI_MewrenBandit_NotFound",invalid_dialogue="IGUI_MewrenBandit_InvalidDialogue",invalid_portrait="IGUI_MewrenBandit_InvalidPortrait",invalid_pose="IGUI_MewrenBandit_InvalidPose"}
function C.Send(player,cmd,args)
    if isClient() then sendClientCommand(player,N.MODULE,cmd,args or {})
    elseif N.Server then N.Server.Command(N.MODULE,cmd,player,args or {}) end
end
function C.RequestOpen(player,id,action,interactive)
    C.requestSerial=(C.requestSerial or 0)+1
    C.dialogueRequest=nil;C.openRequest=C.requestSerial
    if interactive then C.interacting=true;C.dialoguePending=getTimestampMs()+5000 end
    local e=C.entries[id]
    C.Send(player,"open",{id=id,action=action,face=interactive==true,lease=e and e.lease,request=C.openRequest})
end
-- One interaction stays active across dialogue -> business-window handoff.
function C.FinishInteraction(window)
    if window and C.interactionWindow~=window then return end
    local active=C.interactionWindow
    if C.interactionGrant then C.interactionGrant.valid=false end
    C.interacting=false;C.interactionWindow=nil;C.interactionGrant=nil;C.dialoguePending=nil;C.dialogueRequest=nil;C.openRequest=nil
    if active and active:isVisible() then active:setVisible(false);active:removeFromUIManager()end
end
function C.RequestDialogue(player,id)
    if C.interacting then return end
    C.interacting=true;C.dialoguePending=getTimestampMs()+5000
    C.requestSerial=(C.requestSerial or 0)+1;C.dialogueRequest=C.requestSerial
    C.Send(player,"dialogue",{id=id,request=C.dialogueRequest})
end
function C.FindEntry(body)
    local brain=N.Brain(body)
    return brain and C.entries[brain.key]
end
function C.Receive(cmd,data,player)
    if type(data)~="table" then return end
    player=player or getSpecificPlayer(0)
    if cmd=="snapshot" then
        if data.renderProtocol~=N.Stationary.protocol then
            if not C.protocolError then
                C.protocolError=true
                print("[WinterHomeNPC] STATIONARY_PROTOCOL_MISMATCH; update server and Workshop together")
            end
            return
        end
        local entries={}
        for _,e in ipairs(data.entries or {}) do
            if Identity.IsService(e.id) and N.Position(e.position) then entries[e.id]=e end
        end
        if C.epoch~=data.epoch then
            C.bodies={};C.retireIDs={};C.legacyIDs={}
            for id,owned in pairs(data.retiredCarriers or {}) do
                local native=Identity.Normalize(id)
                if owned and native~=0 then C.retireIDs[native]=true end
            end
            for id,service in pairs(data.retiredLegacy or {}) do
                local native=Identity.Normalize(id)
                if native~=0 then C.legacyIDs[native]=service end
            end
        end
        for key,g in pairs(C.grants) do
            local e=entries[g.npcID]
            if C.epoch~=data.epoch or not e or e.lease~=g.lease then g.valid=false;C.grants[key]=nil end
        end
        C.epoch=data.epoch;C.entries=entries;C.retiredCarriers=data.retiredCarriers or {}
        C.retiredLegacy=data.retiredLegacy or {};C.protocolError=nil
        for id in pairs(C.bodies) do if not entries[id] then C.bodies[id]=nil end end
    elseif cmd=="dialogue" then
        local ui=N.InteractionUI;local current=ui and ui.panels[player:getPlayerNum()]
        local initial=C.interacting and C.dialogueRequest and data.request==C.dialogueRequest
        local continuing=C.interacting and current and current.data.story and data.story
            and current.data.story.session==data.story.session and data.story.revision>=current.data.story.revision
        if not initial and not continuing then return end
        C.dialogueRequest=nil;C.dialoguePending=nil
        local e=C.entries[data.id]
        if e and C.epoch==data.epoch and e.lease==data.lease then
            local panel=require("MewrenActivity/Journal/MAC_NPCDialogue").Show(player,player:getPlayerNum(),data)
            if not panel then C.FinishInteraction()end
        else C.FinishInteraction() end
    elseif cmd=="storyClosed" then
        local ui=N.InteractionUI;local panel=ui and ui.panels[player:getPlayerNum()]
        if panel and panel.selectedID==data.id and panel.data.story and panel.data.story.session==data.session then
            panel.data.story=nil;panel:Close()
            if data.message then player:setHaloNote(ui.Message(data.message),230,210,140,300) end
        end
    elseif cmd=="storyPreview" then
        if N.AdminUI and N.AdminUI.StoryPreview then N.AdminUI.StoryPreview(data) end
    elseif cmd=="storyConfig" then
        if N.AdminUI and N.AdminUI.StoryConfig then N.AdminUI.StoryConfig(data) end
    elseif cmd=="result" then
        if C.dialoguePending then C.FinishInteraction() end
        local message=data.reason=="invalid_story" and getText("IGUI_MewrenBandit_StoryInvalidConfig") or getText(reasonKeys[data.reason] or "IGUI_MewrenNPC_UI_014")
        if data.detail then message=message..": "..N.Localize(data.detail) end
        if player then player:setHaloNote(message,230,210,140,300) end
        if N.AdminUI then N.AdminUI.Result(data,message) end
    elseif cmd=="open" then
        local ui=N.InteractionUI;local active=ui and ui.panels[player:getPlayerNum()]
        if data.session and (not C.interacting or not active or not active.data.story or active.data.story.session~=data.session) then return end
        if data.request and data.request~=C.openRequest then return end
        C.openRequest=nil
        local e=C.entries[data.id]
        if not e or C.epoch~=data.epoch or e.lease~=data.lease then C.FinishInteraction();return end
        local view=N.Views[data.view];if not view then C.FinishInteraction();return end
        local ui=N.InteractionUI;local panel=ui and ui.panels[player:getPlayerNum()]
        if panel then panel:Close(true) end
        local ctx={player=player,npcID=data.id,actionID=data.action,ticket=data.ticket,lease=data.lease,valid=true}
        ctx.finish=function(window)C.FinishInteraction(window)end
        local key=data.id..":"..data.action
        if C.grants[key] then C.grants[key].valid=false end
        C.grants[key]=ctx
        local ok,window=pcall(view,ctx,data.data or {})
        C.dialoguePending=nil
        if ok and window then C.interacting=true;C.interactionWindow=window;C.interactionGrant=ctx
        else C.FinishInteraction();if not ok then print("[MewrenBandit] counter view: "..tostring(window)) end end
    elseif cmd=="management" then
        C.management=data
        if N.AdminUI then N.AdminUI.Receive(data) end
    end
end

function C.Body(e)
    if not e or C.entries[e.id]~=e then return end
    local body=C.bodies[e.id]
    if not body then body=Anchor.New(e);C.bodies[e.id]=body else body.definition=e end
    if body:getSquare() then return body end
end
function C.Tick()
    if C.dialoguePending and getTimestampMs()>=C.dialoguePending then C.FinishInteraction() end
    if C.interactionWindow and not C.interactionWindow:isVisible() then C.FinishInteraction() end
    local grant=C.interactionGrant
    if grant then
        local e=C.entries[grant.npcID]
        if not grant.valid or not e or e.lease~=grant.lease or not C.Body(e)
            or not N.Near(grant.player,e.position,N.Config.interactRadius) then C.FinishInteraction() end
    end
end
function C.Nearby(player)
    local out={}
    for _,e in pairs(C.entries) do
        if e.logicalReady and N.Near(player,e.position,N.Config.interactRadius) then
            local body=C.Body(e);local square=body and body:getSquare()
            if square and square:isCanSee(player:getPlayerNum()) then out[#out+1]=e end
        end
    end
    table.sort(out,function(a,b)
        local da=(player:getX()-a.position.x)^2+(player:getY()-a.position.y)^2
        local db=(player:getX()-b.position.x)^2+(player:getY()-b.position.y)^2
        return da==db and a.id<b.id or da<db
    end)
    return out
end
function C.RetireLegacy(body)
    if not C.epoch then return end
    if not body or not instanceof(body,"IsoZombie") or not body:getSquare() then return end
    local id=Identity.GetID(body)
    if id==0 then return end
    local dedicated=C.retireIDs and C.retireIDs[id]
    local legacy=C.legacyIDs and C.legacyIDs[id]
    if not dedicated and not legacy then return end
    local tag=legacy and Identity.Tag(body)
    if not dedicated and (not tag or tag.id~=legacy) then return end
    body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare()
end
function C.BuildMenu(playerNum,menu,worldObjects,test)
    if test then return end
    local player=getSpecificPlayer(playerNum);if not N.Admin(player) then return end
    local square
    for _,o in ipairs(worldObjects or {}) do if o:getSquare() then square=o:getSquare();break end end
    square=square or player:getSquare();if not square then return end
    local pos={x=square:getX()+0.5,y=square:getY()+0.5,z=square:getZ()}
    menu:addOption(getText("IGUI_MewrenNPC_UI_016"),player,function(p)
        require("MewrenBandit/AdminUI").Open(p,pos)
    end)
end

-- Localized clothing lock from IZHumanMannequin/IZMannequinLock.lua.
-- Public-zone policy continues to govern moving/dismantling furniture.
require "TimedActions/ISInventoryTransferAction"
require "ISUI/LootWindow/Handlers/MannequinWearAll"
require "ISUI/LootWindow/Handlers/MannequinSwitchOutfit"
local function locked(container)
    return container and Anchor.Tag(container:getParent())~=nil
end
local originalValid=ISInventoryTransferAction.isValid
function ISInventoryTransferAction:isValid(...)
    if (locked(self.srcContainer) or locked(self.destContainer)) and not N.Admin(self.character) then return false end
    return originalValid(self,...)
end
local function wrapMannequinHandler(handler)
    if not handler or not handler.shouldBeVisible then return end
    local original=handler.shouldBeVisible
    handler.shouldBeVisible=function(self,...)
        if Anchor.Tag(self.object) then return false end
        return original(self,...)
    end
end
wrapMannequinHandler(ISLootWindowObjectControlHandler_MannequinWearAll)
wrapMannequinHandler(ISLootWindowObjectControlHandler_MannequinSwitchOutfit)
require "MewrenBandit/QuickAccess"
Events.OnFillWorldObjectContextMenu.Add(C.BuildMenu)
Events.OnServerCommand.Add(function(module,cmd,args)if module==N.MODULE then C.Receive(cmd,args) end end)
Events.OnTick.Add(C.Tick)
Events.OnZombieUpdate.Add(C.RetireLegacy)
if Events.OnZombieCreate then Events.OnZombieCreate.Add(C.RetireLegacy) end
local function sync()
    for i=0,getNumActivePlayers()-1 do
        local player=getSpecificPlayer(i);if player then C.Send(player,"sync",{}) end
    end
end
Events.OnGameStart.Add(function()
    C.FinishInteraction()
    C.entries={};C.bodies={};C.epoch=nil;C.retiredCarriers={};C.retiredLegacy={}
    C.retireIDs={};C.legacyIDs={}
    sync()
end)
Events.EveryOneMinute.Add(sync)
print("[WinterHomeNPC] STATIONARY_CLIENT_LOADED renderer=world-mannequin simulation=false")
return C
