local root=assert(arg[1])
local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
local function read(path)
 local f=assert(io.open(base..path));local text=f:read('*a');f:close();return text
end
local service=read('server/MewrenCasino/Services.lua')
local ticket=read('server/KnoxGamble_TicketServer.lua')
assert(not ticket:find('sendReplaceItemInContainer',1,true))
assert(ticket:find('V.replace(p,item,fresh)',1,true))
assert(service:find('sendRemoveItemFromContainer(inv,item)',1,true))
assert(service:find('sendAddItemToContainer(inv,fresh)',1,true))
local removeAt=assert(service:find('if V.remove(item,p) then',1,true))
local paidAt=assert(service:find('rec.status="paid"',removeAt,true))
assert(removeAt<paidAt)
print('PASS scratch replacement uses explicit remove/add replication and redemption commits only after removal')
