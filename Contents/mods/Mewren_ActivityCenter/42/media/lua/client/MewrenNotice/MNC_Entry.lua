require "MewrenHUD/MewrenHUD_StandaloneEntry"
require "MewrenNotice/MNC_UI"
local C=MewrenNoticeClient;local K=MNC_Core
if C.entryRegistered then return end
C.entryRegistered=true
MewrenStandaloneEntries.register("MewrenNoticeCenter",{
    order=130,defaultSlot=6,title=function()return getText("IGUI_MewrenHUD_Notice")end,
    icon="media/textures/MewrenActivity/Notice_Ivory.png",
    iconActive="media/textures/MewrenActivity/Notice_Warm.png",
    appearance={normal="media/textures/MewrenActivity/Notice_Ivory.png",warm="media/textures/MewrenActivity/Notice_Warm.png",
        },
    isActive=function()return C.isOpen()end,onClick=function()C.open()end,
})
local D=MewrenHUDEntryStyle;local previous=D.render;local dot=getTexture("media/textures/MewrenActivity/UI_NotificationDot.png")
function D.render(button)
    previous(button)
    local id=button.entryId or (button.entryState and button.entryState.id)
    if id=="MewrenNoticeCenter" and dot and K.Settings.showUnreadIndicators() and C.hasUnread() then
        local size=math.min(48,button.width,button.height)
        button:drawTextureScaled(dot,math.floor((button.width-size)/2+size*34/48+.5),
            math.floor((button.height-size)/2+size*3/48+.5),math.floor(size*10/48+.5),math.floor(size*10/48+.5),1,1,1,1)
    end
end
