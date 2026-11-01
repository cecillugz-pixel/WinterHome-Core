if isServer() then return end
local N=require "MewrenBandit/API"
local Identity=require "MewrenBandit/CarrierIdentity"
require "MewrenBandit/CasinoGuard"
require "MewrenBandit/Vendor/BanditRandom"
require "MewrenBandit/Vendor/BanditPlayer"
require "MewrenBandit/Vendor/BanditProjectile"
require "MewrenBandit/Vendor/BanditZombie"
require "MewrenBandit/Vendor/BanditUpdate"
N.Client=N.Client or {entries={},bodies={},grants={},nextSync=0}
local C=N.Client
require "MewrenBandit/Nameplates"
-- Casino employees stay friendly. The original witness/retaliation behavior would
-- switch to the excluded raider program and is deliberately not part of a counter NPC.
local originalFriendlyFire=MCBanditPlayer.CheckFriendlyFire
MCBanditPlayer.CheckFriendlyFire=function(body,attacker)
    local brain=MCBanditBrain.Get(body)
    if brain and brain.key and string.sub(brain.key,1,11)=="casino.npc." then return end
    return originalFriendlyFire(body,attacker)
end
local reasonKeys={live="IGUI_MewrenNPC_UI_003",placement_saved="IGUI_MewrenNPC_UI_001",
    removed="IGUI_MewrenNPC_UI_002",too_far="IGUI_MewrenNPC_UI_006",admin_required="IGUI_MewrenNPC_UI_011",
    invalid_test_position="IGUI_MewrenNPC_UI_012",service_error="IGUI_MewrenNPC_UI_013",
    waiting_for_loaded_area="IGUI_MewrenNPC_UI_005",npc_limit="IGUI_MewrenBandit_Limit",
    updated="IGUI_MewrenBandit_Updated",invalid_name="IGUI_MewrenBandit_InvalidName",invalid_actions="IGUI_MewrenBandit_InvalidActions",
    empty_outfit="IGUI_MewrenBandit_EmptyOutfit",invalid_outfit="IGUI_MewrenBandit_InvalidOutfit",
    invalid_story_key="IGUI_MewrenBandit_StoryMissing",invalid_npc_key="IGUI_MewrenBandit_InvalidNPCKey",npc_key_locked="IGUI_MewrenBandit_NPCKeyLocked",
    duplicate_npc_key="IGUI_MewrenBandit_DuplicateNPCKey",story_missing="IGUI_MewrenBandit_StoryMissing",
    edit_conflict="IGUI_MewrenBandit_EditConflict",not_found="IGUI_MewrenBandit_NotFound",invalid_dialogue="IGUI_MewrenBandit_InvalidDialogue",invalid_portrait="IGUI_MewrenBandit_InvalidPortrait"}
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
        local entries={}
        for _,e in ipairs(data.entries or {}) do
            if type(e.id)=="string" and N.Position(e.position) then entries[e.id]=e end
        end
        for key,g in pairs(C.grants) do
            local e=entries[g.npcID]
            if C.epoch~=data.epoch or not e or e.lease~=g.lease then g.valid=false;C.grants[key]=nil end
        end
        C.epoch=data.epoch;C.entries=entries;C.onlineEntries={};C.persistentEntries={}
        for _,e in pairs(entries) do
            if e.carrierIdentityVersion==Identity.VERSION and type(e.bodyID)=="number" then
                C.persistentEntries[Identity.IDKey(e.bodyID)]=e
            end
            if type(e.bodyOnlineID)=="number" and e.bodyOnlineID>=0 and e.bodyID~=nil then
                C.onlineEntries[e.bodyOnlineID]=e
            end
        end
        -- The existing actor update refreshes ownership without rescanning.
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
    elseif cmd=="carrierRemoved" then
        if data.epoch~=C.epoch or type(data.bodyOnlineID)~="number" or data.bodyOnlineID<0 then return end
        local cell=getCell();local list=cell and cell:getZombieList()
        if list then
            for i=list:size()-1,0,-1 do
                local body=list:get(i)
                if body:getOnlineID()==data.bodyOnlineID and MCBanditUtils.GetZombieID(body)==data.bodyID then
                    body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare()
                end
            end
        end
        -- The existing actor update refreshes ownership without rescanning.
    elseif cmd=="remove" then
        for id,e in pairs(C.entries) do
            if e.bodyID==data.bodyID then
                if C.onlineEntries and e.bodyOnlineID~=nil then C.onlineEntries[e.bodyOnlineID]=nil end
                C.entries[id]=nil;C.bodies[id]=nil
            end
        end
        local list=getCell():getZombieList()
        for i=list:size()-1,0,-1 do
            local body=list:get(i)
            if (type(data.bodyOnlineID)=="number" and data.bodyOnlineID>=0
                and body:getOnlineID()==data.bodyOnlineID)
                or ((not isClient() or data.bodyOnlineID==nil) and MCBanditUtils.GetZombieID(body)==data.bodyID) then
                body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare()
            end
        end
    end
end
function C.Body(e)
    if not e then return nil end
    if not isClient() then return MCBanditZombie.GetInstanceById(e.bodyID) end
    local body=C.bodies[e.id]
    if not body and e.bodyID and MCBanditZombie.GetInstanceById then
        body=MCBanditZombie.GetInstanceById(e.bodyID)
    end
    if body and not body:isDead() and body:getSquare() then
        local bound=N.Binding(body)
        if bound and bound.id==e.id and bound.bodyID==e.bodyID then
            C.bodies[e.id]=body;return body
        end
    end
end
function C.ObserveBody(body)
    -- No global scans: the existing Bandits update directly indexes this actor.
    local e=N.Binding(body)
    if e and not body:isDead() then C.bodies[e.id]=body end
end
function C.Tick()
    if C.dialoguePending and getTimestampMs()>=C.dialoguePending then C.FinishInteraction() end
    if C.interactionWindow and not C.interactionWindow:isVisible() then C.FinishInteraction() end
    -- NPC bodies are indexed by their own create/update callbacks.
    -- Interaction distance follows the existing fixed service body.
    for id,e in pairs(C.entries) do
        local body=C.Body(e)
        C.bodies[id]=body
        if body and not body:isDead() then
            -- IngameState.OnTick runs after IsoWorld.update. Reassert this in
            -- the existing bound-entry loop, after IsoZombie resets shootable.
            require("MewrenBandit/FixedPost").Hold(body)
            e.position={x=body:getX(),y=body:getY(),z=body:getZ()}
        end
    end
    local grant=C.interactionGrant
    if grant then
        local entry=C.entries[grant.npcID];local body=entry and C.Body(entry)
        if not grant.valid or not entry or entry.lease~=grant.lease or not body
            or not N.Near(grant.player,entry.position,N.Config.interactRadius) then C.FinishInteraction() end
    end
    if getTimestampMs()<C.nextSync then return end
    C.nextSync=getTimestampMs()+5000
    for i=0,getNumActivePlayers()-1 do
        local player=getSpecificPlayer(i);if player then C.Send(player,"sync",{}) end
    end
end
function C.Nearby(player)
    local out={}
    for _,e in pairs(C.entries) do
        local body=C.Body(e)
        if body and not body:isDead() then
            local pos={x=body:getX(),y=body:getY(),z=body:getZ()}
            if N.Near(player,pos,N.Config.interactRadius) then out[#out+1]=e end
        end
    end
    table.sort(out,function(a,b)
        local da=(player:getX()-a.position.x)^2+(player:getY()-a.position.y)^2
        local db=(player:getX()-b.position.x)^2+(player:getY()-b.position.y)^2
        if da==db then return a.id<b.id end
        return da<db
    end)
    return out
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
require "MewrenBandit/QuickAccess"
Events.OnServerCommand.Add(function(module,cmd,args) if module==N.MODULE then C.Receive(cmd,args) end end)
Events.OnTick.Add(C.Tick)
Events.OnFillWorldObjectContextMenu.Add(C.BuildMenu)
Events.OnGameStart.Add(function()
    C.FinishInteraction()
    C.entries={};C.bodies={};C.onlineEntries={};C.persistentEntries={};C.epoch=nil;C.nextSync=0
end)
print("[MewrenBandit] CLIENT_LOADED version="..N.VERSION.." NPC_UPDATE=registered")
return C
