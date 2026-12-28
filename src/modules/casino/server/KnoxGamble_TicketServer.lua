-- The server owns every ticket result and consumed status; the original scratch UI is preserved.
if isClient() then return end
require "KnoxGamble_Server"
local V=require "MewrenCasino/Services"
local Quest=require "MewrenCasino/QuestBridge"
local KG=KnoxGamble;local TK=KG.Tickets;local S=KG.Server
KG.TicketServer={};local TS=KG.TicketServer
TS.giveItem=V.give
local function state(p,item,rec,id)
    S.reply(p,"scState",{itemId=item:getID(),type=rec.kind,grid=rec.grid,prize=rec.prize,top=rec.top,
        done=rec.status=="scratched",code=rec.prize==0 and TK.code(id) or nil})
end
function TS.handle(p,cmd,args)
    args=args or {}
    if TK.enabled==false then return S.reply(p,"scClosed",{message=KnoxGamble.M("IGUI_WinterHome0844_8573b709825c")}) end
    if not MewrenCasino.Accounts.card(p) then return S.reply(p,"scClosed",{message=MewrenCasino.text("IGUI_MewrenCasino_Local_0045")}) end
    if cmd~="sc_open" and cmd~="sc_done" then return end
    local item=V.find(p,args.itemId);local rec,id=V.ticket(p,item)
    if not rec or (rec.status~="issued" and rec.status~="scratched") then
        return S.reply(p,"scClosed",{message=getText("IGUI_MewrenCasino_Local_0043")})
    end
    if cmd=="sc_done" and rec.status=="issued" then
        local fresh=instanceItem(TK.INFO[rec.kind].scratched)
        if not fresh then return S.reply(p,"scClosed",{message=getText("IGUI_MewrenCasino_Local_0044")}) end
        local inv=item:getContainer();local md=fresh:getModData()
        md.mcTicket=id;md.kgTicket=id;md.kgType=rec.kind;md.kgGrid=rec.grid;md.kgPrize=rec.prize;md.kgTop=rec.top;md.scratched=true
        rec.status="scratched";inv:Remove(item);inv:AddItem(fresh)
        if isServer() then pcall(function() sendReplaceItemInContainer(inv,item,fresh) end) end
        V.sync(p,fresh);item=fresh
        rec.scratchedAt=getTimestamp();MewrenCasino.Accounts.markMetaDirty();Quest.ticketChanged(p,id,rec)
        Quest.record(p,"CASINO_TICKET_SCRATCHED",{ticketId=id,grantKey=rec.grantKey},1,id)
    end
    state(p,item,rec,id)
end
