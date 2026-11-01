require "MewrenTrading/event_handlers"
require "MewrenHUD/MewrenHUD_StandaloneEntry"
if YeseMarket == nil or YeseMarket.HUDEntryLoaded then return end
YeseMarket.HUDEntryLoaded = true

local function marketText()
    local ok, value = pcall(function()
        return getText("IGUI_MewrenHUD_Market")
    end)
    if ok and value and value ~= "" and value ~= "IGUI_MewrenHUD_Market" then
        return value
    end
    return "Survivor Market"
end

local function loadHudTexture(prefix, w)
    local tex = getTexture("media/textures/" .. prefix .. "_" .. tostring(w) .. ".png")
    if tex then
        return tex
    end
    return getTexture("media/textures/" .. prefix .. "_64.png")
        or getTexture("media/textures/" .. prefix .. "_48.png")
end

local function isVisible(control)
    return control ~= nil
        and control.getIsVisible ~= nil
        and control:getIsVisible()
end

local function isMarketOpen()
    local window = YeseMarket and YeseMarket.Window or nil
    return window ~= nil
        and window.getIsVisible ~= nil
        and window:getIsVisible()
end

local function onMarketHudButton(panel)
    if not panel then
        return
    end

    -- Match the vanilla sidebar behavior: click once to open, click again to close.
    if isMarketOpen() then
        local window = YeseMarket.Window
        if window and window.close then
            window:close()
        elseif window and window.setVisible then
            window:setVisible(false)
        end
        return
    end

    local playerNum = 0
    if panel.chr and panel.chr.getPlayerNum then
        local ok, value = pcall(function()
            return panel.chr:getPlayerNum()
        end)
        if ok and value ~= nil then
            playerNum = value
        end
    end

    if YeseMarket and YeseMarket.Open then
        YeseMarket.Open(playerNum)
    end
end

-- The entry layer owns placement; the existing market owns its window.
MewrenStandaloneEntries.register("SurvivorMarket", {
    order=100, defaultSlot=1, title=marketText,
    icon="media/textures/MewrenHUD/Market_Ivory.png",
    iconActive="media/textures/MewrenHUD/Market_Warm.png",
    appearance={normal="media/textures/MewrenHUD/Market_Ivory.png",warm="media/textures/MewrenHUD/Market_Warm.png",
        },
    isActive=isMarketOpen,
    onClick=function(playerNum)
        onMarketHudButton({chr=getSpecificPlayer(playerNum)})
    end,
})
