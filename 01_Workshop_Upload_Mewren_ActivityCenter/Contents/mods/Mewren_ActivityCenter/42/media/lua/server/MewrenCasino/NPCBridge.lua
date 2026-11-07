if isClient() then return end
local R=require "MewrenCasino/NPCDefinitions"
local V=require "MewrenCasino/Services"
local permissions={buyCard="membership",bindCard="membership",reissueCard="membership",exchange="chips",ticket="tickets",cashTickets="tickets",tradeLosers="tickets",gift="gifts"}
local linked=false
local function register()
    if linked then return end
    -- The absence of the NPC mod is normal; core casino services still initialise.
    local N=MewrenNPC
    if type(N)~="table" or type(N.RegisterService)~="function" then return end
    if not R.Register(N) then return end
    -- NPC v0.8.10 builds its selectable action catalog from the label/actionID
    -- on registered services. Preset deletion must NOT remove these entries.
    -- Preserve the original action IDs for already-saved NPC assignments.
    local serviceNames={
        membership="IGUI_MewrenNPC_UI_023", -- member registration
        chips="IGUI_MewrenNPC_UI_024",      -- chip exchange
        tickets="IGUI_MewrenNPC_UI_025",    -- ticket services
        gifts="IGUI_MewrenNPC_UI_026",      -- gift counter
    }
    for _,section in ipairs({"membership","chips","tickets","gifts"}) do
        local sectionID=section
        N.RegisterService("casino."..sectionID,{
            label=N.Text(serviceNames[sectionID]),
            actionID=sectionID,
            onOpen=function(player,def,action)
            V.handshake(player)
            return {view="casino.counter",data={section=sectionID}}
        end})
    end
    V.NPCGuard=function(player,command,args)
        local section=permissions[command]
        if not section or type(args)~="table" then return false end
        local S=N.Server
        if type(S)~="table" or type(S.Authorize)~="function" then return false end
        local ctx=S.Authorize(player,args.npcID,args.npcAction,args.npcTicket)
        return ctx~=nil and ctx.action and ctx.action.service=="casino."..section
    end
    linked=true
    print("[MewrenCasino] optional NPC server services registered")
end
-- Register after both modules have had the chance to load; no OnTick polling.
Events.OnServerStarted.Add(register)
Events.OnGameStart.Add(function() if not isServer() then register() end end)
return V
