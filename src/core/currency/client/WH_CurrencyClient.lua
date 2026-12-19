-- WinterHome Core: lightweight client cache for all 6 server currencies.
local Meta = require "Core/WH_CurrencyMeta"

WH_CurrencyClient = WH_CurrencyClient or {}
local C = WH_CurrencyClient

C.balances = C.balances or {}
local listeners = {}

for i = 1, #Meta.ORDER do
    local cid = Meta.ORDER[i]
    if C.balances[cid] == nil then C.balances[cid] = 0 end
end

function C.getBalance(rawCurrencyId)
    local cid = Meta.normalize(rawCurrencyId)
    if not cid then return 0 end
    return tonumber(C.balances[cid]) or 0
end

function C.getAll()
    local copy = {}
    for i = 1, #Meta.ORDER do
        local cid = Meta.ORDER[i]
        copy[cid] = tonumber(C.balances[cid]) or 0
    end
    return copy
end

function C.onChange(callback)
    if type(callback) ~= "function" then return end
    listeners[#listeners + 1] = callback
end

function C.requestSync(player)
    local p = player or (getSpecificPlayer and getSpecificPlayer(0))
    if not p then return end
    if isClient and isClient() and type(sendClientCommand) == "function" then
        sendClientCommand(p, "WH_Currency", "Sync", {})
    elseif WH_Currency and type(WH_Currency.syncClient) == "function" then
        WH_Currency.syncClient(p)
    end
end

function C.receive(moduleName, command, args)
    if moduleName ~= "WH_Currency" or command ~= "Balances" or type(args) ~= "table" then return end
    local incoming = args.balances
    if type(incoming) ~= "table" then return end
    for i = 1, #Meta.ORDER do
        local cid = Meta.ORDER[i]
        if incoming[cid] ~= nil then
            C.balances[cid] = math.max(0, math.floor(tonumber(incoming[cid]) or 0))
        end
    end
    for i = 1, #listeners do
        pcall(listeners[i], C.balances)
    end
end

if Events and Events.OnServerCommand and not C._attached then
    C._attached = true
    Events.OnServerCommand.Add(C.receive)
    if Events.OnCreatePlayer then
        Events.OnCreatePlayer.Add(function(idx, player)
            if idx == 0 then C.requestSync(player) end
        end)
    end
end

return C
