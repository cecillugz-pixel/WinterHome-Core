-- Same optional launcher contract as the server leaderboard.
require "MewrenHUD/MewrenHUD_StandaloneEntry"
local MCP=require "MewrenCharacterPanel/MCP_Core"
if MCP.hudEntryRegistered then return end

local function isOpen()
    return MCP.window~=nil and MCP.window:getIsVisible()
end

MCP.hudEntryRegistered=MewrenStandaloneEntries.register("CharacterPanel",{
    order=400,defaultSlot=4,
    title=function() return getText("IGUI_MewrenHUD_Character") end,
    icon="media/textures/MewrenCharacterPanel/CharacterPanel_Ivory.png",
    iconActive="media/textures/MewrenCharacterPanel/CharacterPanel_Warm.png",
    appearance={normal="media/textures/MewrenCharacterPanel/CharacterPanel_Ivory.png",
        warm="media/textures/MewrenCharacterPanel/CharacterPanel_Warm.png",
        },
    isActive=isOpen,
    onClick=function() MCP.toggle() end,
})
