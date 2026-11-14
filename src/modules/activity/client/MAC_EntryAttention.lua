-- Shared entry overlay; task rewards and activity reading remain separate sources.
require "MewrenHUD/MewrenHUD_EntryStyle"
require "MewrenActivity/MAC_Client"
local C=MewrenActivityClient
local Tasks=require "MewrenActivity/MAC_TaskNotifications"
if C.entryAttentionBound then return end
C.entryAttentionBound=true
local D=MewrenHUDEntryStyle
local baseRender=D.render
local function isActivity(button)
    return button.entryId=="MewrenActivityCenter"
        or (button.entryState and button.entryState.id=="MewrenActivityCenter")
end
local function isSchedule(button)
    return button.entryId=="MewrenSchedule"
        or (button.entryState and button.entryState.id=="MewrenSchedule")
end
function D.render(button)
    baseRender(button)
    local taskEntry=button.entryId=="MewrenTaskCenter" or (button.entryState and button.entryState.id=="MewrenTaskCenter")
    local taskRewards=taskEntry and Tasks.hasRewards()
    if not ((isActivity(button) and C.hasNotifications())
        or (isSchedule(button) and C.hasClaimableRewards()) or taskRewards) then return end
    local size=math.min(48,button.width,button.height)
    local x=math.floor((button.width-size)/2)+math.floor(size*34/48+.5)
    local y=math.floor((button.height-size)/2)+math.floor(size*3/48+.5)
    local diameter=math.max(1,math.floor(size*10/48+.5))
    C.UITheme.DrawNotificationDot(button,x,y,diameter)
end
-- Also support an entry that was created before this optional overlay loaded.
for _,id in ipairs({"MewrenSchedule","MewrenActivityCenter","MewrenTaskCenter"}) do
    local state=MewrenStandaloneEntries and MewrenStandaloneEntries.states[id]
    if state and state.button then state.button.render=D.render end
    local manager=MewrenHUD and MewrenHUD.manager
    local button=manager and manager.bar and manager.bar.buttons and manager.bar.buttons[id]
    if button then button.render=D.render end
end
