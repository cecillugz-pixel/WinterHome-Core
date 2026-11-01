if isClient() then return end
local N=require "MewrenBandit/API"
local S=require "MewrenBandit/Server"
local Identity=require "MewrenBandit/CarrierIdentity"
local Fixed=require "MewrenBandit/FixedPost"
local function find(id)
    if type(id)~="number" then return nil end
    local list=getCell():getZombieList()
    for i=0,list:size()-1 do local z=list:get(i);if MCBanditUtils.GetZombieID(z)==id then return z end end
end
local function receive(module,command,player,args)
    if type(args)~="table" or not player then return end
    if module~="MCNPC_Sync" and module~="MCNPC_Commands" then return end
    local body=find(args.id)
    if not body or not N.Near(player,{x=body:getX(),y=body:getY(),z=body:getZ()},64) then return end
    local brain=N.Brain(body)
    S.Init()
    local owner=Identity.Owner(S.db,body)
    owner=owner or S.ReservedOwner(body)
    -- Fixed services are server-owned. Ambient-combat health/removal packets
    -- must never kill, deprovision or remove their persistent brains.
    if (owner and S.db.entries[owner]) or Fixed.IsProtected(body,brain) then
        Fixed.Hold(body);return
    end
    if module=="MCNPC_Sync" and command=="Health" then
        if type(args.h)~="number" or args.h~=args.h or args.h<0 or args.h>body:getHealth() then return end
        local nearby=false
        S.Init()
        for id in pairs(S.db.entries) do
            local npc=S.Body(id)
            if npc and math.abs(npc:getZ()-body:getZ())<0.5 and (npc:getX()-body:getX())^2+(npc:getY()-body:getY())^2<36 then nearby=true;break end
        end
        if not nearby then return end
        body:setHealth(args.h)
        if isServer() then sendServerCommand("MCNPC_Combat","UpdateHealth",{id=args.id,h=args.h}) end
    elseif module=="MCNPC_Commands" and command=="BanditRemove" then
        if brain and brain.key and body:isDead() then
            local cluster=GetMCBanditClusterData(args.id);cluster[args.id]=nil;TransmitMCBanditCluster(args.id)
        end
    elseif module=="MCNPC_Commands" and command=="BanditCorpse" then
        -- Corpse conversion remains the game's native death flow.
        return
    end
end
Events.OnClientCommand.Add(receive)
