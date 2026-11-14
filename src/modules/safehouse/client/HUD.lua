if isServer() and not isClient() then return end
require 'MewrenHUD/MewrenHUD_StandaloneEntry'
local C=require 'MewrenSafehouse/Client'
local L=require 'MewrenSafehouse/Localization'
if C.entryReady then return end
C.entryReady=true
MewrenStandaloneEntries.register('MewrenSafehouse',{order=135,defaultSlot=6,
    title=function()return L.text('HudTitle') end,
    icon='media/textures/MewrenHUD/Safehouse_Ivory.png',iconActive='media/textures/MewrenHUD/Safehouse_Warm.png',
    appearance={normal='media/textures/MewrenHUD/Safehouse_Ivory.png',warm='media/textures/MewrenHUD/Safehouse_Warm.png'},
    isActive=function()return C.window and C.window:getIsVisible() or false end,
    onClick=function()
        if C.window and C.window:getIsVisible() then
            C.window:close()
        else
            C.open()
        end
    end,
    onRightClick=function()
        if C.window and C.window:getIsVisible() then
            C.window:close()
        else
            C.open()
        end
    end})
