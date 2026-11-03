-- Registered with the exact standalone/HUD bridge used by Winter Home Market.
if isServer() and not isClient() then return end
require 'MewrenHUD/MewrenHUD_StandaloneEntry'
require 'MewrenGuild_Client'
local G=MewrenGuild
if MewrenGuildClient._entryLoaded then return end
MewrenGuildClient._entryLoaded=true
MewrenStandaloneEntries.register('MewrenGuild',{order=130,defaultSlot=5,
 title=function() return G.tr("IGUI_MewrenHUD_Guild") end,
 icon='media/textures/MewrenGuild/Guild_Ivory.png',
 iconActive='media/textures/MewrenGuild/Guild_Warm.png',
 appearance={normal='media/textures/MewrenGuild/Guild_Ivory.png',warm='media/textures/MewrenGuild/Guild_Warm.png',
 },
 isActive=function()local w=MewrenGuildClient.window;return w and w:getIsVisible() or false end,
 onClick=function()MewrenGuildClient.open() end,
 onRightClick=function()MewrenGuildClient.open() end,
})
