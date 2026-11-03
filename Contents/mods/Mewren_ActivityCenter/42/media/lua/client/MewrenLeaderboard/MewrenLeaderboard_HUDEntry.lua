-- 冬日之家排行榜 HUD：复用整合包共用入口，不再修改 ISEquippedItem。
-- MewrenHUDRegistry 会让外部 HUD 优化模组接管；没有外部 HUD 时由
-- MewrenHUD_StandaloneEntry 自行绘制、定位和处理点击/拖拽。
require "MewrenLeaderboard_Shared"
require "MewrenLeaderboard_Client"
require "MewrenHUD/MewrenHUD_StandaloneEntry"

local LB = MewrenLeaderboard
if LB.HUDEntryLoaded then return end

local function isOpen()
    local window = LB.Window
    return window ~= nil and window.getIsVisible ~= nil and window:getIsVisible()
end

-- 其他模块统一用此接口。排行榜只注册一个入口，杜绝与旧侧栏按钮重复。
LB.HUDEntryLoaded = MewrenStandaloneEntries.register("ServerLeaderboard", {
    order = 140,
    -- 避开整合包当前独立入口的默认位置 1、4、5、6。
    defaultSlot = 2,
    title = function()
        return getText("IGUI_MewrenHUD_Leaderboard")
    end,
    icon = "media/textures/MewrenLeaderboard/Leaderboard_Ivory.png",
    iconActive = "media/textures/MewrenLeaderboard/Leaderboard_Warm.png",
    appearance = {
        normal = "media/textures/MewrenLeaderboard/Leaderboard_Ivory.png",
        warm = "media/textures/MewrenLeaderboard/Leaderboard_Warm.png",
    },
    isActive = isOpen,
    onClick = function(playerNum)
        LB.Toggle(playerNum or 0)
    end,
    onRightClick = function(playerNum)
        LB.Toggle(playerNum or 0)
    end,
})
