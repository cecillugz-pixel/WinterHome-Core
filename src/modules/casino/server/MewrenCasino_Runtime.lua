if isClient() then return end
local C=require "MewrenCasino/Config"
local E=require "MewrenCasino/Accounts"
local V=require "MewrenCasino/Services"
local furniture=require "MewrenCasino/Furniture"
require "MewrenCasino/NPCBridge"
require "MewrenCasino/Gifts"
require "MewrenCasino/QuestBridge"
local function message(p,ok,text,command,requestId)
    C.emit(p,"Mewren_Casino","Result",{ok=ok,message=text or "",command=command,requestId=requestId})
    if command~="state" or not ok then
        print("[MewrenCasino] command="..tostring(command).." request="..tostring(requestId).." result="..(ok and "ok" or "rejected")..(ok and "" or " reason="..tostring(text)))
    end
end
local function nearby(p,args)
    local x,y,z=tonumber(args.x),tonumber(args.y),tonumber(args.z)
    if not E.integer(x,0,100000) or not E.integer(y,0,100000) or not E.integer(z,-32,32) then return nil end
    if math.floor(p:getZ())~=z or (p:getX()-x)^2+(p:getY()-y)^2>100 then return nil end
    return getCell():getGridSquare(x,y,z)
end
function V.spawn(p,args)
    if not V.admin(p) then return false,C.text("IGUI_MewrenCasino_Local_0091") end
    local sq=nearby(p,args);local def=furniture[args.kind];local rows=def and def.faces[args.face]
    if not sq or not rows then return false,C.text("IGUI_MewrenCasino_Local_0092") end
    local cells={}
    for y,row in ipairs(rows) do for x,sprite in ipairs(row) do
        local at=getCell():getGridSquare(sq:getX()+x-1,sq:getY()+y-1,sq:getZ())
        if not at or not at:isFree(false) then return false,C.text("IGUI_MewrenCasino_Local_0093") end
        cells[#cells+1]={square=at,sprite=sprite}
    end end
    local spawned={};local ok,err=pcall(function()
        for _,c in ipairs(cells) do
            local obj=IsoObject.new(c.square,c.sprite,getText(def.labelKey))
            c.square:AddTileObject(obj);spawned[#spawned+1]=obj
        end
    end)
    if not ok then
        for _,obj in ipairs(spawned) do pcall(function() obj:getSquare():transmitRemoveItemFromSquare(obj) end) end
        return false,C.text("IGUI_MewrenCasino_Local_0094")..tostring(err)
    end
    for _,obj in ipairs(spawned) do pcall(function() obj:transmitCompleteItemToClients() end) end
    return true,C.text("IGUI_MewrenCasino_Local_0095")..C.text(def.labelKey)..C.text("IGUI_MewrenCasino_Local_0096")..args.face..C.text("IGUI_MewrenCasino_Local_0097")
end
local function onCommand(module,cmd,p,args)
    if module~="Mewren_Casino" or not p then return end
    args=type(args)=="table" and args or {}
    -- One trusted identity resolution per request; no separate protocol gate,
    -- repeated lookup, or 150ms rejection of valid transactions.
    if not E.id(p) then
        local errorKey=(C.usesSteamIdentity() and not E.bridgeReady())
            and "IGUI_MewrenCasino_SteamBridgeMissing"
            or (C.usesSteamIdentity() and "IGUI_MewrenCasino_Local_0098" or "IGUI_MewrenCasino_CharacterIdentityPending")
        return message(p,false,C.text(errorKey),cmd,args.mcRequestId)
    end
    local ok,result,notice=pcall(function()
        if cmd=="state" then V.handshake(p);return true end
        if cmd=="spawn" or cmd=="zoneStart" or cmd=="zoneEnd" then
            if not V.admin(p) then return false,C.text("IGUI_MewrenCasino_Local_0091") end
            if cmd=="spawn" then return V.spawn(p,args) end
            local sq=nearby(p,args);if not sq then return false,C.text("IGUI_MewrenCasino_Local_0104") end
            local a=E.account(p);local db=E.db();db.config=db.config or {zones={},servicePoints={}}
            if cmd=="zoneStart" then a.zoneDraft={x=sq:getX(),y=sq:getY(),z=sq:getZ()};return true,C.text("IGUI_MewrenCasino_Local_0105") end
            if cmd=="zoneEnd" then
                local d=a.zoneDraft;if not d or d.z~=sq:getZ() then return false,C.text("IGUI_MewrenCasino_Local_0106") end
                db.config.zones[#db.config.zones+1]={x1=math.min(d.x,sq:getX()),x2=math.max(d.x,sq:getX()),y1=math.min(d.y,sq:getY()),y2=math.max(d.y,sq:getY()),z=d.z}
                a.zoneDraft=nil;C.Config.zones=db.config.zones;E.markMetaDirty();E.saveMeta();E.push(p);if isServer() and sendServerCommand then sendServerCommand("Mewren_Casino","Zones",{zones=C.Config.zones}) end;return true,C.text("IGUI_MewrenCasino_Local_0107")
            end

        end
        return V.call(p,cmd,args)
    end)
    if not ok then print("[MewrenCasino] command="..tostring(cmd).." error="..tostring(result));message(p,false,C.text("IGUI_MewrenCasino_Local_0109"),cmd,args.mcRequestId)
    else message(p,result,notice,cmd,args.mcRequestId) end
end
C.LocalCommand=onCommand
Events.OnClientCommand.Add(onCommand)
local function initialise()
    local d=E.db()
    if d.config then C.Config.zones=d.config.zones or {};C.Config.servicePoints=d.config.servicePoints or {} end
    local v=SandboxVars and SandboxVars.MewrenCasino or {}
    local function number(key,default,lo,hi)
        local n=tonumber(v[key]);if not n or n~=n then return default end
        return math.floor(math.max(lo,math.min(hi,n)))
    end
    C.Config.cardPrice=number("CardPrice",C.Config.cardPrice,1,1000000)
    C.Config.pointsPer=number("PointsPer",C.Config.pointsPer,1,1000000)
    for _,kind in ipairs({"lucky","sevens","gold","jackpot"}) do C.Config.ticketPrices[kind]=number("Ticket_"..kind,C.Config.ticketPrices[kind],1,1000000) end
    local keys={"Bronze","Silver","Gold","Platinum"}
    for i,t in ipairs(C.Config.tiers) do
        t.at=number(keys[i].."At",t.at,0,100000000)
        t.second=number(keys[i].."Losers",t.second,3,100)
        t.days=math.max(1,math.min(30,tonumber(v[keys[i].."Days"]) or t.days))
        t.spins=math.max(1,math.min(20,tonumber(v[keys[i].."Spins"]) or t.spins))
    end
    if V.pruneTerminalTickets then V.pruneTerminalTickets() end
    print("[MewrenCasino] "..C.VERSION.." IDENTITY="..(C.usesSteamIdentity() and "STEAM" or "CHARACTER_TEST").."; existing market wallet only")
    print("[MewrenCasino] SETTLEMENT="..C.SETTLEMENT_POLICY.." TICKET_PRIZES=redeemable WHEEL_PRIZES=redeemable")
    if isServer() and C.usesSteamIdentity() then
        print("[MewrenCasino] STEAM_BRIDGE="..(E.bridgeReady() and "mewren-steam-identity-v1" or "MISSING_OR_INCOMPATIBLE"))
    end
end
Events.OnServerStarted.Add(initialise)
Events.OnGameStart.Add(function()if not isServer() then initialise() end end)
-- Remove prohibited loot entries after every distribution merge; no full-map or player scan.
local function noLoot()
    local blocked={ ["KnoxGamble.RewardsCard"]=true }
    for _,info in pairs(KnoxGamble.Tickets.INFO) do blocked[info.item]=true;blocked[info.scratched]=true end
    blocked[KnoxGamble.Tickets.RECEIPT or "KnoxGamble.ClaimReceipt"]=true
    local visited={}
    local function walk(t)
        if type(t)~="table" or visited[t] then return end;visited[t]=true
        if type(t.items)=="table" then
            for i=#t.items-1,1,-2 do if blocked[t.items[i]] then table.remove(t.items,i+1);table.remove(t.items,i) end end
        end
        for _,v in pairs(t) do if type(v)=="table" then walk(v) end end
    end
    for _,root in pairs({SuburbsDistributions,Distributions,ProceduralDistributions,VehicleDistributions,BagsAndContainers}) do walk(root) end
end
Events.OnPostDistributionMerge.Add(noLoot)

-- Load every game handler explicitly; do not depend on directory enumeration order.
require "KnoxGamble_SlotServer"
require "KnoxGamble_RouletteServer"
require "MewrenCasino/HouseCards"
require "KnoxGamble_ThreeCardServer"
require "KnoxGamble_BoardServer"
require "KnoxGamble_DartServer"
require "KnoxGamble_PokerServer"
require "KnoxGamble_CrapsServer"
require "KnoxGamble_MahjongServer"
require "KnoxGamble_TicketServer"
require "KnoxGamble_WheelServer"
require "KnoxGamble_RewardsServer"
