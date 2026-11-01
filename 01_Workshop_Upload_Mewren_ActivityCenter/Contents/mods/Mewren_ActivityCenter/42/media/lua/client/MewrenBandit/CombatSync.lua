if isServer() then return end
require "MewrenBandit/Client"
local N=require "MewrenBandit/API"
local Fixed=require "MewrenBandit/FixedPost"
Events.OnServerCommand.Add(function(module,cmd,args)
    if module~="MCNPC_Combat" or cmd~="UpdateHealth" or type(args)~="table" then return end
    local body=MCBanditZombie.GetInstanceById(args.id)
    if body and (Fixed.IsProtected(body,N.Brain(body)) or N.Binding(body)) then
        Fixed.Hold(body);return
    end
    if body and type(args.h)=="number" and args.h<body:getHealth() then body:setHealth(args.h) end
end)
