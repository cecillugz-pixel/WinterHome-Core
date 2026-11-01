-- Actual stationary modules and original service protocol; game APIs are mocks.
-- Run: luatex --luaonly stationary_contract.lua <package/full-project-root> server|client
local root=assert(arg[1]);local role=assert(arg[2])
local base=root.."/mod_source/42/media/lua/"
local probe=io.open(base.."shared/MewrenBandit/API.lua","r")
if probe then probe:close() else
    base=root.."/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/"
end
package.path=base.."shared/?.lua;"..base..role.."/?.lua;"..package.path
local checks=0
local function check(ok,label)assert(ok,label);checks=checks+1;print("PASS "..label)end
local now=0;local loaded=true;local canSee=true;local sent={};local uuid=0
function getTimestampMs()return now end
function getRandomUUID()uuid=uuid+1;return "fixture-"..uuid end
function isClient()return role=="client"end
function isServer()return role=="server"end
function isIngameState()return true end
function getText(s)return s end
function instanceof(b,k)return b and b.kind==k end
local forbidden=function()error("forbidden zombie/combat/world-scan operation")end
addZombiesInOutfit=forbidden;VirtualZombieManager={instance={createRealZombieNow=forbidden}}
WinterHomeNPCNativeBind=forbidden;WinterHomeNPCNativeUnbind=forbidden;WinterHomeNPCNativeStatus=forbidden
Hook=setmetatable({},{__index=function()error("stationary mode accessed a combat Hook")end})
local events={}
-- Mirror actual B42 event names instead of fabricating every unknown lookup.
-- This catches misspellings such as OnLoadGridSquare at module-load time.
Events={}
for _,name in ipairs({"EveryOneMinute","LoadGridsquare","OnClientCommand","OnDisconnect",
    "OnFillWorldObjectContextMenu","OnGameStart","OnMainMenuEnter","OnPreUIDraw",
    "OnServerCommand","OnServerStarted","OnTick","OnZombieUpdate"}) do
    Events[name]={Add=function(fn)events[name]=events[name] or {};table.insert(events[name],fn)end,
        Remove=function()end}
end
local square={isCanSee=function()return canSee end,isFree=function()return false end}
local props={}
function square:getX()return 10 end
function square:getY()return 10 end
function square:getZ()return 0 end
function square:getObjects()return {size=function()return #props end,get=function(_,i)return props[i+1]end}end
function square:transmitRemoveItemFromSquare(object)object.removed=true end
local cell={getGridSquare=function()return loaded and square or nil end,getZombieList=forbidden}
function getCell()return cell end
local N=require "MewrenBandit/API"
local function player(x)
    return {x=x or 10.5,y=10.5,z=0,getX=function(s)return s.x end,getY=function(s)return s.y end,
        getZ=function(s)return s.z end,isDead=function()return false end,getPlayerNum=function()return 0 end,
        getOnlineID=function()return 4 end,getUsername=function()return "steam-fixture-user"end,
        getAccessLevel=function()return "admin"end,getSquare=function()return square end}
end
local p=player()
function getSpecificPlayer()return p end
function getNumActivePlayers()return 1 end
function getOnlinePlayers()return {size=function()return 1 end,get=function()return p end}end
function sendServerCommand(_,module,cmd,data)sent[#sent+1]={cmd=cmd,data=data}end
function sendClientCommand(_,module,cmd,data)sent[#sent+1]={cmd=cmd,data=data}end
local definition={id="casino.npc.1",npcKey="npc_existing",name="Existing",lease=7,
    position={x=10.5,y=10.5,z=0},actions={{id="trade",label="Trade",service="demo"}},
    appearance={clothing={Shirt="Base.Shirt_FormalWhite"},tint={}},appearanceRevision=2,
    carrierIdentityVersion=1,nativeCarrierRawID=201,carrierOutfitID=201,
    story={entry="old-saved-story"},customField="must-preserve"}
local legacy={id="casino.npc.2",name="Legacy",lease=2,position=definition.position,
    actions={},carrierOutfitID=303}
local db={entries={[definition.id]=definition,[legacy.id]=legacy},serial=2,
    carriers={["201"]={key=definition.id,owned=true}},accounts={steamFixture={balance=17}}}
local function zombie(id,tag)
    local b={kind="IsoZombie",id=id,removed=0,md=tag and {MewrenNPC=tag} or {}}
    function b:getPersistentOutfitID()return self.id end
    function b:getSquare()return self.removed==0 and square or nil end
    function b:getModData()return self.md end
    function b:getEmitter()return {stopAll=function()end}end
    function b:removeFromWorld()self.removed=self.removed+1 end
    function b:removeFromSquare()end
    b.setHealth=forbidden;b.setInvulnerable=forbidden;b.setNoDamage=forbidden;b.setAvoidDamage=forbidden
    return b
end
-- Old automatically loaded entry points must be physically absent in the full
-- release, so they cannot re-register listeners by file enumeration.
local retired={"shared/MewrenIntegrated/NPC/HitGuard.lua","shared/MewrenBandit/FixedPost.lua",
    "shared/MewrenBandit/NativeGuard.lua","shared/MewrenBandit/FixedRoster.lua",
    "shared/MewrenBandit/Vendor/BanditGMD.lua","client/MewrenBandit/FixedStartup.lua",
    "client/MewrenBandit/CombatSync.lua","client/MewrenBandit/Vendor/BanditUpdate.lua",
    "client/MewrenBandit/Vendor/BanditZombie.lua","client/MewrenBandit/Vendor/BanditRandom.lua",
    "client/MewrenBandit/Vendor/BanditProjectile.lua","server/MewrenBandit/CombatSync.lua",
    "server/MewrenBandit/Vendor/BanditServerSpawner.lua","server/MewrenBandit/Vendor/BanditSave.lua"}
for _,rel in ipairs(retired)do
    local file=io.open(base..rel,"r")
    if file then file:close();error("legacy runtime still present: "..rel)end
end
check(true,"old NPC automatic-load modules are absent rather than a second runtime")
local Saved=require "MewrenBandit/SavedCarrier"
check(Saved.Normalize(32769)==1 and Saved.Normalize(-2147450880)==-2147483648
    and Saved.Normalize(4294967295)==4294934527,"saved identity normalization preserves signed IDs and clears only hat bit")
check(not events.OnWeaponHitCharacter and not events.OnHitZombie and not events.OnWeaponSwingHitPoint,
    "automatic legacy module loads register no damage/hit protection callbacks")
check(not events.EveryOneMinute and not events.OnZombieUpdate,
    "legacy cache scans, projectiles and zombie takeover do not register")
if role=="server" then
    ModData={getOrCreate=function(key)assert(key=="MewrenBanditServices_v1");return db end}
    package.loaded["MewrenBandit/StoryLibrary"]={Load=function()end,Get=function()end}
    package.loaded["MewrenBandit/CasinoStorySetup"]={BindExisting=function()end}
    local opened=0
    package.loaded["MewrenBandit/CasinoStoryAccess"]={allowed=function()return true end,
        visible=function()return true end,opened=function()opened=opened+1 end}
    package.loaded["MewrenBandit/StoryServer"]={sessions={},Tick=function()end,Invalidate=function()end,
        StartInteraction=function()return true end,Open=function()return false end}
    package.loaded["MewrenBandit/Presentation"]={DefaultText=function()return "saved dialogue"end,default="portrait01"}
    N.Services.demo={onOpen=function()return {view="demo",data={unchanged=true}}end}
    local S=require "MewrenBandit/Server";S.Init()
    check(S.db==db and db.entries[definition.id]==definition and definition.lease==7
        and definition.story.entry=="old-saved-story" and db.accounts.steamFixture.balance==17,
        "original save table, service IDs, leases, stories and unrelated account fields survive")
    local anchor=S.Spawn(definition)
    check(type(anchor)=="table" and anchor.stationaryAnchor and anchor:getX()==10.5,
        "placement returns a logical coordinate anchor without allocating any actor")
    check(N.Binding(zombie(400))==nil and N.Brain(zombie(400))==nil,
        "ordinary zombie cannot acquire a stationary binding or brain")
    p.x=11.5
    S.Command(N.MODULE,"dialogue",p,{id=definition.id,request=1})
    check(sent[#sent].cmd=="dialogue" and sent[#sent].data.id==definition.id
        and sent[#sent].data.lease==7,"existing dialogue command protocol remains functional")
    check(definition.facing~=nil,"interaction records a saved facing direction without moving an entity")
    local ok=S.OpenService(p,definition.id,"trade",false,7)
    local packet=sent[#sent].data
    check(ok==true and opened==1 and packet.view=="demo",
        "existing business-open path calls service and returns its view")
    check(S.Authorize(p,definition.id,"trade",packet.ticket)~=nil,"ticket authorizes original user at the saved coordinate")
    local other=player();other.getUsername=function()return "other"end
    check(S.Authorize(other,definition.id,"trade",packet.ticket)==nil,"ticket remains bound to original username/identity")
    p.x=99
    check(S.Authorize(p,definition.id,"trade",packet.ticket)==nil,"stationary services retain server-side distance checks")
    p.x=10.5;now=120001
    check(S.Authorize(p,definition.id,"trade",packet.ticket)==nil,"expired tickets remain rejected")
    loaded=false
    check(S.Body(definition.id)==nil and db.entries[definition.id]==definition,
        "unloaded square hides interaction without deleting definition or queuing a spawn")
    for t=1,30 do now=t*60000;S.Tick()end
    loaded=true
    check(S.Body(definition.id)~=nil and definition.nativeCarrierRawID==201,
        "loaded post returns naturally after prolonged unload; saved carrier history untouched")
    S.Snapshot(p);local snapshot=sent[#sent].data
    check(snapshot.renderProtocol==N.Stationary.protocol and snapshot.entries[1].appearanceRevision==2,
        "snapshot carries original appearance and explicit stationary protocol")
    local packets=#sent;S.Snapshot(p)
    check(#sent==packets,"unchanged stationary definitions do not continuously retransmit appearance data")
    S.Command(N.MODULE,"sync",p,{})
    check(#sent==packets+1,"explicit reconnect sync can refresh unchanged definitions")
    check(S.snapshotTokens[4]~=nil and S.snapshotTokens[p]==nil,
        "snapshot cache uses bounded online IDs rather than player userdata")
    -- Exercise the original casino bridge with the new real authorization path.
    local handshakes=0
    local V={handshake=function()handshakes=handshakes+1 end}
    package.loaded["MewrenCasino/Services"]=V
    require "MewrenCasino/NPCBridge"
    for _,fn in ipairs(events.OnServerStarted or {})do fn()end
    check(N.Services["casino.membership"]~=nil,"original casino NPC bridge registers against stationary API")
    definition.actions[#definition.actions+1]={id="membership",label="Membership",service="casino.membership"}
    check(S.OpenService(p,definition.id,"membership",false,7)==true and handshakes==1,
        "real casino bridge opens its counter view through stationary service")
    local casinoTicket=sent[#sent].data.ticket
    local args={npcID=definition.id,npcAction="membership",npcTicket=casinoTicket}
    check(V.NPCGuard(p,"buyCard",args)==true and V.NPCGuard(p,"exchange",args)==false,
        "casino command authorization retains ticket and section restrictions")
    local ordinary=zombie(400);ordinary.md.brain={key=definition.id};S.RetireLegacy(ordinary)
    check(ordinary.removed==0,"stale NPC brain alone cannot retire or protect an ordinary zombie")
    local old=zombie(201);S.RetireLegacy(old);S.RetireLegacy(old)
    check(old.removed==1,"dedicated registered old carrier retires once without any damage setter")
    local ambiguous=zombie(303);S.RetireLegacy(ambiguous)
    check(ambiguous.removed==0,"legacy generic outfit ID alone never removes an ordinary zombie")
    local tagged=zombie(303,{id=legacy.id,engine="bandits-42.21"});S.RetireLegacy(tagged)
    check(tagged.removed==1,"exact legacy tag and saved identity permit one-time retirement")
    local ordinaryProp={kind="IsoMannequin",getModData=function()return {}end}
    local ownedProp={kind="IsoMannequin",getModData=function()return {MewrenNPC={id=legacy.id,engine="mannequin"}}end}
    props={ordinaryProp,ownedProp};S.RetirePost(square)
    check(ownedProp.removed and not ordinaryProp.removed,
        "saved-post mannequin migration requires an exact owned tag and preserves ordinary props")
    S.Remove(definition.id);check(db.entries[definition.id]==nil and db.entries[legacy.id]~=nil,
        "administrator deletion removes only the selected logical service")
else
    package.loaded["MewrenBandit/Nameplates"]={}
    package.loaded["MewrenBandit/QuickAccess"]={}
    local buildCalls,models=0,0;local fail=true;local paused=false
    local failConstructor=false
    local function list()
        local values={}
        return {contains=function(_,v)return values[v]==true end,
            add=function(_,v)values[v]=true end,remove=function(_,v)values[v]=nil end}
    end
    local temporary=list();local objects=list();local queued=list()
    function cell:getObjectList()return objects end
    function cell:getAddList()return queued end
    function square:getLocalTemporaryObjects()return temporary end
    function isGamePaused()return paused end
    package.loaded["MewrenBandit/StationaryAppearance"]={Build=function(e)
        buildCalls=buildCalls+1
        return {id=e.id,isFemale=function()return e.female==true end,
            getHumanVisual=function()return {}end,getItemVisuals=function(_,out)out.loaded=true end}
    end}
    ISUI3DModel={new=forbidden}
    ItemVisuals={new=function()return {}end}
    local dirs={}
    for _,name in ipairs({"E","SE","S","SW","W","NW","N","NE"})do
        dirs[name]={name=name};dirs[#dirs+1]=dirs[name]
    end
    IsoDirections=dirs
    function IsoDirections.fromAngle(x,y)
        local index=math.floor((math.atan2(y,x)+math.pi/8)/(math.pi/4)+8)%8+1
        return dirs[index]
    end
    function getSprite(name)return {name=name}end
    local mannequins={}
    IsoMannequin={new=function(c,q,sprite)
        assert(c==cell and q==square and sprite,"static model needs a loaded square and native sprite")
        models=models+1
        if failConstructor then error("constructor failed before returning an object")end
        local m={square=q,sprite=sprite,alpha={},atlas=nil};mannequins[#mannequins+1]=m
        function m:setSquare(v)self.square=v end
        function m:setDoRender(v)self.render=v;if v and not self.atlas and not self.atlasBlocked then self.atlas={}end end
        function m:setAlpha(i,v)self.alpha[i]=v end
        function m:setTargetAlpha()end
        function m:setMannequinScriptName(v)self.script=v end
        function m:getHumanVisual()return {copyFrom=function()
            if fail then error("native visual initialization unavailable")end
            self.visualCopied=true
        end}end
        function m:getWornItems()return {setFromItemVisuals=function(_,v)self.items=v end}end
        function m:rotate(v)self.direction=v;self.atlas=nil end
        function m:getAtlasTexture()return self.atlas end
        m.addToWorld=forbidden;m.removeFromWorld=forbidden
        return m
    end}
    function isoToScreenX()error("world renderer must not project to UI pixels")end
    function isoToScreenY()error("world renderer must not project to UI pixels")end
    local C=require "MewrenBandit/Client"
    local R=require "MewrenBandit/StationaryRenderer"
    check(events.LoadGridsquare and #events.LoadGridsquare==1
        and Events.OnLoadGridSquare==nil,
        "renderer registers the exact B42 LoadGridsquare event name")
    local function snapshot(epoch,rev,entries)
        local e={id=definition.id,name=definition.name,lease=7,position=definition.position,
            logicalReady=true,appearanceRevision=rev or 2,brain={key=definition.id},facing={x=12,y=10.5}}
        return {epoch=epoch or "one",renderProtocol=N.Stationary.protocol,entries=entries or {e},
            retiredCarriers={["201"]=true},retiredLegacy={["303"]=legacy.id}}
    end
    C.Receive("snapshot",snapshot());R.Draw()
    check(models==1 and not R.IsReady(0,definition.id),"partial native initialization is not reported as ready")
    for i=1,100 do now=i;C.Receive("snapshot",snapshot());R.Draw()end
    check(models==1 and buildCalls==1,"render frames and identical snapshots cannot bypass minute retry")
    fail=false;now=60000;R.Recover();R.Draw()
    local state=R.views[definition.id];local model=state.model
    check(models==1 and R.IsReady(0,definition.id),"minute recovery repairs the SAME native model, not a new object")
    check(not objects:contains(model) and not queued:contains(model) and temporary:contains(model),
        "one model joins only the local temporary map-object list, not simulation or network queues")
    model.atlasBlocked=true;model.atlas=nil;now=now+1;R.Draw()
    check(not R.IsReady(0,definition.id),
        "temporary-list membership without a generated native texture is not reported as interactive-ready")
    local repairBuilds=buildCalls;now=now+60000;R.Recover();R.Draw()
    check(models==1 and state.model==model and buildCalls==repairBuilds+1 and not R.IsReady(0,definition.id),
        "minute recovery rebuilds the SAME prop when its native body texture remains pending")
    model.atlasBlocked=false;R.Draw()
    check(R.IsReady(0,definition.id),"native texture completion enables interaction without reconstructing the model")
    temporary:remove(model);R.Draw()
    check(not R.IsReady(0,definition.id) and #C.Nearby(p)==0,
        "model without temporary map-list membership is not considered interactive-ready")
    now=now+60000;R.Recover();R.Draw()
    check(temporary:contains(model) and models==1 and R.IsReady(0,definition.id),
        "minute recovery reattaches the SAME model to the temporary map-object list")
    check(not events.OnPreUIDraw and state.x==10.5 and state.y==10.5 and state.z==0,
        "world renderer uses the saved map square and has no UI overlay render event")
    check(#C.Nearby(p)==1,"ready visible display retains the original quick-access service entry")
    check(state.direction==IsoDirections.E,"initial saved east-facing uses native world axes")
    for i=1,10 do now=now+20;R.Draw()end
    check(models==1 and state.model==model and temporary:contains(model),
        "camera/render frames retain one native map model without repositioning or resizing it")
    C.entries[definition.id].facing={x=10.5,y=9}
    now=now+50;R.Draw()
    check(state.angle<0 and state.angle>-math.pi/2 and state.direction~=IsoDirections.N,
        "interaction advances through native directions instead of snapping to the final orientation")
    for i=1,20 do now=now+50;R.Draw()end
    check(math.abs(state.angle+math.pi/2)<0.00001 and state.direction==IsoDirections.N,
        "stepped native turn reaches the requested saved direction")
    local across=R.Turn(math.rad(179),math.rad(-179),0.01)
    check(across>math.rad(179),"turning across +/-180 degrees takes the shortest two-degree path")
    local a,b=0,0
    for i=1,10 do a=R.Turn(a,math.pi,0.02)end
    for i=1,4 do b=R.Turn(b,math.pi,0.05)end
    check(math.abs(a-b)<0.00001,"turn speed depends on elapsed time rather than frame count")
    paused=true;local before=state.angle
    C.entries[definition.id].facing={x=12,y=10.5};now=now+50;R.Draw();paused=false
    check(state.angle==before,"paused game does not advance display rotation")
    check(type(C.Body(C.entries[definition.id]))=="table" and N.Binding(zombie(400))==nil,
        "service bindings remain plain anchors and never bind ordinary zombies")
    C.Receive("snapshot",snapshot());R.Draw()
    check(models==1 and state.model==model,"unchanged metadata retains the same native model")
    canSee=false;R.Draw()
    check(not R.IsReady(0,definition.id) and #C.Nearby(p)==0 and model.alpha[0]==0,
        "hidden square hides both world model and local interaction")
    canSee=true;R.Draw()
    check(models==1 and R.IsReady(0,definition.id),"visibility return reuses the same model")
    loaded=false;R.Draw()
    check(not temporary:contains(model) and not R.IsReady(0,definition.id),"unloaded square detaches its local model")
    loaded=true;R.OnSquare(square);R.Draw()
    check(temporary:contains(model) and models==1 and R.IsReady(0,definition.id),
        "square reload reattaches the SAME native model")
    C.Receive("snapshot",snapshot("one",3));R.Draw()
    check(models==1 and R.views[definition.id].model==model,
        "appearance revision updates the existing model without duplicate generation")
    local menuOptions={};local menu={addOption=function(_,label,who,fn)
        menuOptions[#menuOptions+1]={label=label,player=who,callback=fn}
    end}
    local oldClient=isClient;local oldAccess=p.getAccessLevel
    isClient=function()return false end;p.getAccessLevel=function()return ""end
    for _,fn in ipairs(events.OnFillWorldObjectContextMenu or {})do fn(0,menu,{},false)end
    check(#menuOptions==1 and menuOptions[1].player==p,
        "single-player non-admin receives the original NPC management context-menu entry")
    isClient=oldClient;menuOptions={}
    for _,fn in ipairs(events.OnFillWorldObjectContextMenu or {})do fn(0,menu,{},false)end
    check(#menuOptions==0,"multiplayer non-admin still cannot open NPC management")
    p.getAccessLevel=oldAccess
    local oldCount=getNumActivePlayers
    getNumActivePlayers=function()return 2 end;R.Draw()
    check(models==1 and state.model==model and model.alpha[0]==1 and model.alpha[1]==1,
        "split-screen views share one world model rather than overlapping independent copies")
    getNumActivePlayers=oldCount
    local shown=0
    package.loaded["MewrenActivity/Journal/MAC_NPCDialogue"]={Show=function()shown=shown+1;return {}end}
    C.RequestDialogue(p,definition.id);local request=sent[#sent].data.request
    C.Receive("dialogue",{id=definition.id,epoch="one",lease=7,request=request})
    check(shown==1,"original dialogue request/response path opens existing dialogue view")
    local ordinary=zombie(400);C.RetireLegacy(ordinary)
    check(ordinary.removed==0,"client migration never modifies ordinary zombie damage or lifetime")
    local tagged=zombie(303,{id=legacy.id,engine="bandits-42.21"});C.RetireLegacy(tagged)
    check(tagged.removed==1,"client retires only positively identified legacy carrier")
    local old=zombie(201);C.RetireLegacy(old);C.RetireLegacy(old)
    check(old.removed==1,"client dedicated carrier retirement is idempotent")
    C.Receive("snapshot",snapshot("two",3));R.Draw()
    check(models==2 and not temporary:contains(model),
        "new server epoch releases the old temporary model and reconstructs from saved definition")
    C.Receive("snapshot",{entries={},epoch="two"})
    check(C.entries[definition.id]~=nil,"old zombie-server protocol cannot overwrite stationary state")
    C.Receive("snapshot",snapshot("two",3,{}))
    check(next(R.views)==nil and next(C.bodies)==nil,"admin deletion/interest removal disposes display and anchor")
    failConstructor=true;local beforeModels=models
    C.Receive("snapshot",snapshot("three",3));R.Draw()
    failConstructor=false;now=now+60000;R.Recover();R.Draw()
    check(models==beforeModels+1 and not R.IsReady(0,definition.id),
        "constructor exception does not allocate additional untrackable models on retry")
    check(not objects:contains(R.views[definition.id].model) and not queued:contains(R.views[definition.id].model),
        "stationary renderer never registers a player, moving character or network object")
    R.Reset()

end
check(not events.OnWeaponHitCharacter and not events.OnHitZombie and not events.OnWeaponSwingHitPoint,
    "complete stationary runtime still has zero NPC hit callbacks")
print("PASS total="..checks.." role="..role.." (mocked PZ APIs; no native rendering or multiplayer acceptance)")
