require "MewrenTrading/protocol"
require "MewrenTrading/client_api"

YeseMarket = YeseMarket or {}
if YeseMarket.UIActionsLoaded then
    return YeseMarket.UIActions
end
YeseMarket.UIActionsLoaded = true

local Actions = {}
YeseMarket.UIActions = Actions

local function isKnownCommand(command)
    local protocol = YeseMarket.Protocol or {}
    local C2S = protocol.C2S or {}
    for _, known in pairs(C2S) do
        if known == command then
            return true
        end
    end
    return false
end

function Actions.Send(command, args)
    if not isKnownCommand(command) then
        return false, "unknown client command: " .. tostring(command)
    end
    if not YeseMarket.SendMarketCommand then
        return false, "SendMarketCommand is unavailable"
    end
    if command=="RequestTradePage" and getTimestampMs then
        YeseMarket.UITradeLastRequestAt=getTimestampMs()
    end
    return YeseMarket.SendMarketCommand(command, args or {})
end

return Actions
