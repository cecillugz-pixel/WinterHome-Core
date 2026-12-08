if isClient() then return end
local N=require "MewrenBandit/API"
local Appearance=require "MewrenBandit/Appearance"
local Poses=require "MewrenBandit/WorldPoses"
local Anchor=require "MewrenBandit/StationaryAnchor"
local Rich=require "MewrenBandit/NativeAppearance"
local P=require "MewrenBandit/Presentation"
local D=require "MewrenBandit/Story"
local JSON=require "MewrenActivity/MAC_JSON"
local Library=require "MewrenBandit/StoryLibrary"
local M={}
local function send(player,cmd,data)
    local S=N.Server;data=data or {};data.epoch=S.epoch
    if isServer() then sendServerCommand(player,N.MODULE,cmd,data)
    elseif N.Client then N.Client.Receive(cmd,data,player) end
end
local function result(player,reason,id,detail)
    send(player,"result",{reason=reason,id=id,detail=detail})
end
local function actionList(ids)
    if type(ids)~="table" or #ids>32 then return nil end
    local catalog={};for _,a in ipairs(N.ActionCatalog()) do catalog[a.id]=a end
    local out,seen={},{}
    for _,id in ipairs(ids) do
        if type(id)~="string" or not catalog[id] or seen[id] then return nil end
        seen[id]=true
        local a=catalog[id];out[#out+1]={id=a.id,label=a.label,service=a.service}
    end
    return out
end
function M.List(player,selected)
    local S=N.Server;local entries={}
    for id,d in pairs(S.db.entries) do
        local body=S.Body(id)
        local activeStory=S.EffectiveStory(d)
        local row={id=id,npcKey=d.npcKey or id,hasCustomKey=d.npcKey~=nil,name=d.name,position=N.Copy(d.position),lease=d.lease,
            actions=N.Copy(d.actions),live=body~=nil,direction=Anchor.DirectionID(d,body and body:getObject()),
            appearanceRevision=d.appearanceRevision or 0,customName=d.customName==true,pose=d.pose or Poses.default,
            appearance=N.Copy(d.appearance or Appearance.Default()),
            dialogue=d.dialogue or P.DefaultText(),portrait=d.portrait or P.default,
            dialogueMode=d.dialogueMode or "simple",storyKey=d.storyKey,storyMissing=d.storyKey and not activeStory or false,
            storyTitle=activeStory and activeStory.title,storyCount=activeStory and #activeStory.nodes or 0}
        entries[#entries+1]=row
    end
    table.sort(entries,function(a,b)return a.id<b.id end)
    send(player,"management",{entries=entries,catalog=N.ActionCatalog(),storyCatalog=Library.Catalog(),poseCatalog=Poses.Catalog(),selected=selected})
end
local function invalidate(id)
    if N.Server.Story then N.Server.Story.Invalidate(id) end
    for token,g in pairs(N.Server.tickets) do if g.id==id then N.Server.tickets[token]=nil end end
end
function M.Command(player,args)
    if not N.Admin(player) then result(player,"admin_required");return end
    local S=N.Server;S.Init()
    if args.operation=="list" then M.List(player);return end
    local existing=S.db.entries[args.id]
    -- Position-only operation bypasses unrelated story, name and outfit edits.
    if args.operation=="move" then
        if not existing then result(player,"not_found");return end
        if args.expectedLease~=existing.lease then result(player,"edit_conflict");M.List(player,existing.id);return end
        local ok,why,changed=S.Move(existing,args.position)
        if not ok then result(player,why,existing.id);return end
        if changed then invalidate(existing.id) end
        result(player,"moved",existing.id);S.Snapshot(player);M.List(player,existing.id);return
    end
    if existing and (args.operation=="update" or args.operation=="remove" or args.operation=="storyLoad") and args.expectedLease~=existing.lease then
        result(player,"edit_conflict");M.List(player);return
    end
    if args.operation=="storyPreview" then
        if not Library.ValidKey(args.storyKey) then result(player,"invalid_story_key");return end
        local file=Library.Get(args.storyKey)
        if not file then result(player,"story_missing",nil,args.storyKey);return end
        send(player,"storyPreview",{storyKey=args.storyKey,storyJSON=JSON.encode(file),id=args.id})
        return
    end
    if args.operation=="storyLoad" then
        if not existing then result(player,"not_found");return end
        send(player,"storyConfig",{id=existing.id,lease=existing.lease,dialogueMode=existing.dialogueMode or "simple",storyJSON=existing.story and JSON.encode(existing.story) or ""})
        return
    end
    local selectedKey=args.storyKey
    if selectedKey==nil and existing then selectedKey=existing.storyKey end
    if selectedKey~=nil and selectedKey~="" and (not Library.ValidKey(selectedKey) or not Library.Get(selectedKey)) then
        result(player,"story_missing",args.id,tostring(selectedKey):sub(1,128));return
    end
    if selectedKey=="" then selectedKey=nil end
    -- Only the creator can choose a permanent key. Legacy characters can bind once.
    local requestedKey=args.npcKey
    if requestedKey=="" then requestedKey=nil end
    if requestedKey~=nil and not (Library.ValidKey(requestedKey) or requestedKey:match("^casino%.npc%.%d+$")) then
        result(player,"invalid_npc_key");return
    end
    if args.operation=="create" and requestedKey and requestedKey:match("^casino%.npc%.%d+$") then
        result(player,"invalid_npc_key");return
    end
    if existing and not requestedKey then requestedKey=existing.npcKey or existing.id end
    if existing and existing.npcKey and requestedKey~=existing.npcKey then
        result(player,"npc_key_locked",args.id);return
    end
    for otherID,other in pairs(S.db.entries) do
        if otherID~=args.id and requestedKey and ((other.npcKey or otherID)==requestedKey or otherID==requestedKey) then
            result(player,"duplicate_npc_key");return
        end
    end
    local story
    if args.storyJSON~=nil and args.storyJSON~="" then
        local why;story,why=D.Parse(args.storyJSON)
        if not story then result(player,"invalid_story",args.id,tostring(why):sub(1,1024));return end
    elseif args.storyJSON~=nil and type(args.storyJSON)~="string" then result(player,"invalid_story");return end
    local mode=args.dialogueMode or (existing and existing.dialogueMode) or "simple"
    if mode~="simple" and mode~="story" then result(player,"invalid_story",args.id,N.Text("IGUI_MewrenBandit_StoryModeInvalid"));return end
    local candidateStory=(selectedKey and Library.Get(selectedKey)) or story or (existing and existing.story)
    if mode=="story" and not candidateStory then result(player,"invalid_story",args.id,N.Text("IGUI_MewrenBandit_StoryImportFirst"));return end
    local function storyActions(actions)
        local ids={};for _,a in ipairs(actions) do ids[a.id]=true end
        for _,node in ipairs(candidateStory and candidateStory.nodes or {}) do
            for _,o in ipairs(node.options or {}) do if o.service and not ids[o.service] then return false end end
        end
        return true
    end
    local dialogue,portrait
    if args.dialogue~=nil then dialogue=P.Text(args.dialogue);if not dialogue then result(player,"invalid_dialogue");return end end
    if args.portrait~=nil then portrait=P.Get(args.portrait) and args.portrait;if not portrait then result(player,"invalid_portrait");return end end
    local d=S.db.entries[args.id]
    if d and args.expectedLease and args.expectedLease~=d.lease then result(player,"edit_conflict");M.List(player);return end
    local selectedDirection=args.direction
    if args.operation=="create" or args.operation=="update" then
        if selectedDirection==nil then
            selectedDirection=d and Anchor.DirectionID(d,Anchor.Find(d)) or Anchor.DEFAULT_DIRECTION
        end
        if not Anchor.ValidDirection(selectedDirection) then result(player,"invalid_direction");return end
    end
    local selectedPose=args.pose or (d and d.pose) or Poses.default
    if (args.operation=="create" or args.operation=="update") and not Poses.ValidEdit(selectedPose,d and d.pose) then result(player,"invalid_pose");return end
    if args.operation=="create" then
        local pos=N.Position(args.position)
        if not pos or not N.Near(player,pos,8) then result(player,"invalid_test_position");return end
        local count=0;for _ in pairs(S.db.entries) do count=count+1 end
        if count>=N.Config.maxNPCs then result(player,"npc_limit");return end
        local name=N.ValidName(args.name)
        if not name then result(player,"invalid_name");return end
        local actions=actionList(args.actionIDs==nil and {} or args.actionIDs)
        if not actions then result(player,"invalid_actions");return end
        if not storyActions(actions) then result(player,"invalid_story",args.id,N.Text("IGUI_MewrenBandit_StoryMissingServiceAction"));return end
        local appearance
        if args.outfit=="editor" then
            appearance=Rich.Validate(args.appearance)
            if not appearance then result(player,"invalid_appearance");return end
        elseif args.outfit=="copy" then
            appearance=Appearance.Capture(player)
            if not appearance then result(player,"empty_outfit");return end
        elseif args.outfit and args.outfit~="uniform" and args.outfit~="keep" then result(player,"invalid_outfit");return end
        if appearance and appearance.schema==2 then
            appearance.forename=name;appearance.surname=""
        end
        local nextSerial=S.db.serial+1
        local id="casino.npc."..tostring(nextSerial)
        local fixedKey=requestedKey or id
        for oldID,old in pairs(S.db.entries) do
            if (old.npcKey or oldID)==fixedKey or oldID==fixedKey then
                result(player,"duplicate_npc_key");return
            end
        end
        d={id=id,npcKey=fixedKey,storyKey=selectedKey,name=name,customName=true,actions=actions,position=pos,lease=1,
            dialogue=dialogue or P.DefaultText(),portrait=portrait or P.default,dialogueMode=mode,story=N.Copy(story),
            direction=selectedDirection,appearance=appearance,appearanceRevision=appearance and 1 or 0,pose=selectedPose}
        S.db.serial=nextSerial
        S.db.entries[id]=d
        S.InvalidateMapMarkers()
        S.reservedPosts=nil;S.recoveryPosts=nil
        local ok,why=pcall(S.Spawn,d)
        if not ok then print("[MewrenBandit] creation failed: "..tostring(why)) end
        result(player,not ok and "service_error" or (S.Body(id) and "live" or "placement_saved"),id)
    elseif d and args.operation=="update" then
        local name=N.ValidName(args.name)
        local actions=actionList(args.actionIDs)
        if not name then result(player,"invalid_name");return end
        if not actions then result(player,"invalid_actions");return end
        if not storyActions(actions) then result(player,"invalid_story",args.id,N.Text("IGUI_MewrenBandit_StoryMissingServiceAction"));return end
        local appearance
        if args.outfit=="editor" then
            appearance=Rich.Validate(args.appearance)
            if not appearance then result(player,"invalid_appearance");return end
        elseif args.outfit=="copy" then
            appearance=Appearance.Capture(player)
            if not appearance then result(player,"empty_outfit");return end
        elseif args.outfit=="uniform" then appearance=Appearance.Default()
        elseif args.outfit~="keep" then result(player,"invalid_outfit");return end
        if appearance and appearance.schema==2 then
            appearance.forename=name;appearance.surname=""
        end
        if appearance and appearance.schema~=2 and d.appearance and d.appearance.schema==2 then
            appearance=Rich.WithLegacyClothes(d.appearance,appearance)
        end
        -- Validate the full edit before changing any persisted definition.
        if d.name~=name then S.InvalidateMapMarkers() end
        d.name=name;d.customName=true;d.actions=actions
        Anchor.FixDirection(d,selectedDirection)
        d.dialogueMode=mode
        if not d.npcKey and requestedKey and requestedKey~=d.id then d.npcKey=requestedKey end
        d.storyKey=selectedKey
        if story and not selectedKey then d.story=N.Copy(story) end
        if dialogue~=nil then d.dialogue=dialogue end
        if portrait then d.portrait=portrait end
        local poseChanged=(d.pose or Poses.default)~=selectedPose
        d.pose=selectedPose
        if appearance then d.appearance=appearance end
        if appearance or poseChanged then d.appearanceRevision=(d.appearanceRevision or 0)+1 end
        -- Historical native appearance data can contain an older name. Keep it
        -- as a mirror of the authoritative d.name, not a second naming field.
        if d.appearance and d.appearance.schema==2 then
            d.appearance.forename=name;d.appearance.surname=""
        end
        d.lease=d.lease+1;invalidate(d.id)
        S.ApplyDefinition(d,S.FindBrain(d.id))
        result(player,"updated",d.id)
    elseif d and args.operation=="remove" then
        S.Remove(d.id);result(player,"removed",d.id)
    elseif d and args.operation=="status" then
        result(player,S.Body(d.id) and "live" or "waiting_for_loaded_area",d.id)
    else result(player,"not_found");return end
    S.Snapshot(player);M.List(player,d and d.id)
end
return M

