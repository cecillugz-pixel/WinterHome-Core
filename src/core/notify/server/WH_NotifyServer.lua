-- WinterHome Core: server-side unified reward and notification banner dispatcher.
-- Presentation failure never fails a reward grant.
if isClient and isClient() then return {} end

local Notify = require "Core/WH_Notify"

WH_NotifyServer = WH_NotifyServer or {}
local S = WH_NotifyServer
S.serial = S.serial or 0

function S.show(player, kind, title, key, rewards)
    if not player then return false end
    if kind ~= "new" and kind ~= "complete" and kind ~= "reward" and kind ~= "info" then
        return false
    end
    local ok, result = pcall(function()
        S.serial = S.serial + 1
        local data = {
            kind = kind,
            title = Notify.clean(title),
            key = tostring(key or ("notice:" .. S.serial)),
        }
        data.id = kind .. ":" .. data.key
        if kind == "reward" then
            data.rewards = Notify.rewards(rewards)
            if #data.rewards == 0 then return false end
        elseif data.title == "" then
            return false
        end
        if isServer and isServer() and type(sendServerCommand) == "function" then
            sendServerCommand(player, Notify.MODULE, "show", data)
        elseif WH_NotifyClient and type(WH_NotifyClient.show) == "function" then
            WH_NotifyClient.show(data)
        end
        return true
    end)
    if not ok then
        if not S.warned then
            S.warned = true
            print("[WH_NotifyServer] delivery failed: " .. tostring(result))
        end
        return false
    end
    return result == true
end

function S.reward(player, rewards, key)
    return S.show(player, "reward", nil, key, rewards)
end

return S
