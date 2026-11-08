-- 
MewrenCasino = MewrenCasino or {}
local C = MewrenCasino
C.VERSION = "0.8.57"
C.SETTLEMENT_POLICY = "redeemable-winnings-v1"
-- Send translation tokens; dedicated servers do not own the player's locale.
function C.text(key)
    if isServer() then return "{MC:"..key.."}" end
    return getText(key)
end
function C.localize(value)
    if type(value)~="string" then return value end
    local text=value:gsub("{MC:([%w_]+)}",function(key) return getText(key) end)
    if text:match("^IGUI_MewrenCasino_[%w_]+$") then return getText(text) end
    return text
end
function C.localizeData(value)
    if type(value)=="table" then for key,v in pairs(value) do value[key]=C.localizeData(v) end;return value end
    return C.localize(value)
end
C.Config = {
    maxTransaction = 1000000, maxBalance = 2000000000,
    cardPrice = 100, reissuePrice = 100, pointsPer = 10, pointScale = 100,
    tiers = {
        {id="bronze",name=C.text("IGUI_MewrenCasino_Local_0111"),at=0,second=10,days=1,spins=1},
        {id="silver",name=C.text("IGUI_MewrenCasino_Local_0112"),at=1000,second=7,days=1,spins=1},
        {id="gold",name=C.text("IGUI_MewrenCasino_Local_0113"),at=5000,second=5,days=1,spins=1},
        {id="platinum",name=C.text("IGUI_MewrenCasino_Local_0114"),at=10000,second=5,days=1,spins=2},
    },
    ticketPrices = {lucky=50,sevens=70,gold=90,jackpot=150},
    -- NPC
    zones = {}, servicePoints = {}, -- each service call is authorised by its entry point
    -- 
    wheelUpgradePolicy = "next_period",
}
-- Only an explicit server sandbox false enables character-based testing.
function C.usesSteamIdentity()
    local v=SandboxVars and SandboxVars.MewrenCasino
    return not (v and v.RequireSteamID==false)
end
function C.emit(player,module,command,args)
    if isServer() then return sendServerCommand(player,module,command,args or {}) end
    if MewrenCasinoClient and MewrenCasinoClient.Receive then return MewrenCasinoClient.Receive(module,command,args or {}) end
end
function C.inZone(x,y,z)
    for _,v in ipairs(C.Config.zones) do
        if x>=v.x1 and x<=v.x2 and y>=v.y1 and y<=v.y2 and (v.z==nil or math.floor(z)==v.z) then return true end
    end
    return false
end
function C.tier(points)
    local found=C.Config.tiers[1]
    for _,t in ipairs(C.Config.tiers) do if points>=t.at then found=t end end
    return found
end
function C.day(epoch) return math.floor((epoch+28800)/86400) end
return C
