if isServer() then return end
local N=require "MewrenBandit/API"
if N.casinoStoryContextLoaded then return end
N.casinoStoryContextLoaded=true
local function place(player,position,role)
    N.Client.Send(player,"casinoStorySetup",{role=role,position=position})
end
Events.OnFillWorldObjectContextMenu.Add(function(index,context,objects,test)
    if test then return end
    local p=getSpecificPlayer(index);if not p or not N.Admin(p) or not N.Client then return end
    local sq
    for _,object in ipairs(objects) do if object.getSquare then sq=object:getSquare();if sq then break end end end
    sq=sq or p:getSquare();if not sq then return end
    local position={x=sq:getX()+.5,y=sq:getY()+.5,z=sq:getZ()}
    context:addOption(getText("IGUI_MewrenCasinoStory_PlaceGustav"),p,place,position,"gustav")
    context:addOption(getText("IGUI_MewrenCasinoStory_PlaceMia"),p,place,position,"mia")
end)

-- This build supports isolated singleplayer testing without a Steam bridge.
Events.OnGameStart.Add(function()
    if isServer() or isClient() then return end
    SandboxVars=SandboxVars or {}
    SandboxVars.MewrenActivityCenter=SandboxVars.MewrenActivityCenter or {}
    SandboxVars.MewrenCasino=SandboxVars.MewrenCasino or {}
    SandboxVars.MewrenActivityCenter.UseSteamID=false
    SandboxVars.MewrenCasino.RequireSteamID=false
end)
