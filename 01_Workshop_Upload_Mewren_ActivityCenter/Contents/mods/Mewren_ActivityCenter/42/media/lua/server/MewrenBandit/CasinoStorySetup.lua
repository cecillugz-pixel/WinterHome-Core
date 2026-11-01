-- Bind existing named people; an administrator may place a missing person at a real counter.
if isClient() then return end
local N=require "MewrenBandit/API"
local Setup={}
local roles={gustav={story="wh4_gustav",name=getText("IGUI_WinterHomeIdentity_3f85d8279c73"),key="npc_gustav"},
    mia={story="wh4_mia",name=getText("IGUI_WinterHomeIdentity_8fc0cea9fcf0"),key="npc_mia"}}
local function candidates(role)
    local out={};local S=N.Server
    for _,d in pairs(S.db.entries) do
        local name=tostring(d.name or ""):lower()
        local match=d.storyKey==roles[role].story or d.npcKey==roles[role].key
        if role=="gustav" then match=match or name:find(getText("IGUI_WinterHomeIdentity_72377cf5a233"),1,true) or name:find("gustav",1,true)
        else match=match or name==getText("IGUI_WinterHomeIdentity_8fc0cea9fcf0") or name=="mia" end
        if match then out[#out+1]=d end
    end
    table.sort(out,function(a,b)return a.id<b.id end);return out
end
local function bind(d,role)
    local S=N.Server;local key=roles[role].story
    if not S.Library.Get(key) then return false end
    if d.storyKey~=key or d.dialogueMode~="story" then
        S.db.casinoStoryBackup=S.db.casinoStoryBackup or {}
        if not S.db.casinoStoryBackup[d.id] then
            S.db.casinoStoryBackup[d.id]={dialogueMode=d.dialogueMode,storyKey=d.storyKey,story=N.Copy(d.story),actions=N.Copy(d.actions)}
        end
        d.storyKey=key;d.dialogueMode="story";d.lease=d.lease+1
        if S.Story then S.Story.Invalidate(d.id) end
    end
    d.portrait=role=="mia" and "portrait21" or "portrait24"
    if role=="mia" then
        d.actions=d.actions or {};local found={}
        for _,a in ipairs(d.actions) do found[a.id]=true end
        local labels={membership="IGUI_MewrenNPC_UI_023",chips="IGUI_MewrenNPC_UI_024",tickets="IGUI_MewrenNPC_UI_025",gifts="IGUI_MewrenNPC_UI_026"}
        for _,id in ipairs({"membership","chips","tickets","gifts"}) do
            if not found[id] then d.actions[#d.actions+1]={id=id,label=N.Text(labels[id]),service="casino."..id} end
        end
    end
    return true
end
function Setup.BindExisting()
    local S=N.Server;if not S or not S.db then return end
    for _,role in ipairs({"gustav","mia"}) do
        local choices=candidates(role)
        if #choices==1 then bind(choices[1],role)
        elseif #choices>1 then print("[CasinoStory] multiple "..role.." NPCs; select wh4_ story explicitly in existing NPC manager") end
    end
end
function Setup.Place(player,args)
    if not N.Admin(player) or not roles[args.role] then return end
    local S=N.Server;local choices=candidates(args.role)
    if #choices>0 then
        if #choices==1 and bind(choices[1],args.role) then S.Snapshot(player);S.Send(player,"result",{reason="updated",id=choices[1].id}) end
        return
    end
    local pos=N.Position(args.position)
    if not pos or not N.Near(player,pos,8) then return end
    local sq=getCell():getGridSquare(math.floor(pos.x),math.floor(pos.y),pos.z)
    if not sq or not sq:isFree(false) then S.Send(player,"result",{reason="invalid_test_position"});return end
    local role=roles[args.role]
    local oldSpawn=S.Spawn
    -- Apply the fixed woman's visual before the existing creator first spawns her.
    S.Spawn=function(d)
        if d.storyKey=="wh4_mia" then
            d.female=true;d.appearance={clothing={Shirt="Base.Shirt_FormalWhite",Pants="Base.Trousers_Suit",Shoes="Base.Shoes_Black"},tint={}}
        end
        return oldSpawn(d)
    end
    local ok,err=pcall(function()
        require("MewrenBandit/AdminServer").Command(player,{operation="create",name=role.name,npcKey=role.key,
            position=pos,outfit="uniform",dialogueMode="story",storyKey=role.story,portrait=args.role=="mia" and "portrait21" or "portrait24",
            actionIDs=args.role=="mia" and {"membership","chips","tickets","gifts"} or {}})
    end)
    S.Spawn=oldSpawn
    if not ok then print("[CasinoStory] placement: "..tostring(err)) end
end
return Setup
