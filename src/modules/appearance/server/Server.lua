-- WinterHome Appearance Design Center: server entry point.
-- Integrates with MewrenBandit (NPC service & authorization) and YeseMarketServer (Winter Coins).
-- Event-driven only; zero polling ticks.
if isClient() then return end

local N = require "MewrenBandit/API"
local M = require "WinterHomeAppearance/Appearance"
local L = require "WinterHomeAppearance/Localization"
local A = require "WinterHomeAppearance/Authority"
local Config = require "WinterHomeAppearance/Config"
local Applier = require "WinterHomeAppearance/Applier"

WinterHomeAppearanceServer = WinterHomeAppearanceServer or {}
local S = WinterHomeAppearanceServer

local function economy()
    return YeseMarketServer
end

local function readBalance(player)
    local E = economy()
    if not E or not E.ClampCoins then return nil end
    if type(E.GetCoins) == "function" then
        local ok, bal = pcall(E.GetCoins, player)
        if not ok or type(bal) ~= "number" then return nil end
        return E.ClampCoins(bal)
    end
    if not E.PlayerData then return nil end
    local ok, data = pcall(E.PlayerData, player)
    if not ok or type(data) ~= "table" then return nil end
    return E.ClampCoins(data.coins)
end

local function sendToPlayer(player, cmd, data)
    if isServer() then
        sendServerCommand(player, M.MODULE, cmd, data or {})
    elseif WinterHomeAppearanceClient and WinterHomeAppearanceClient.Receive then
        WinterHomeAppearanceClient.Receive(cmd, data or {}, player)
    end
end

local function broadcastVoiceSync(player, voice)
    if not voice then return end
    local onlineID = player.getOnlineID and player:getOnlineID() or -1
    local username = player.getUsername and player:getUsername() or ""
    local payload = {
        onlineID = onlineID,
        username = username,
        prefix = voice.prefix,
        type = voice.type,
        pitch = voice.pitch,
    }
    if isServer() and getOnlinePlayers then
        local players = getOnlinePlayers()
        if players then
            for i = 0, players:size() - 1 do
                local target = players:get(i)
                if target then
                    sendServerCommand(target, M.MODULE, "syncVoice", payload)
                end
            end
        end
    else
        sendToPlayer(player, "syncVoice", payload)
    end
end

local function countChanges(changes)
    local n = 0
    for _ in pairs(changes or {}) do
        n = n + 1
    end
    return n
end

-- Transaction boundary (single-threaded server tick, apply-and-verify BEFORE charging):
--   1. Snapshot pre-mutation appearance.
--   2. Apply & verify all changed fields on IsoPlayer (no timers/broadcast yet).
--      Any failure restores snapshot immediately; Winter Coins are NEVER touched.
--   3. Charge Winter Coins via YeseMarketServer.Pay (inside pcall).
--      If payment fails or throws, restore snapshot (and refund only if balance actually dropped).
--   4. Commit boundary reached: finalize model/timers/HumanVisual broadcast, record ledger,
--      sync balance, and broadcast voice — all isolated in pcall so non-fatal post-commit
--      notifications never misreport a completed paid transaction as failed.
local function commitAppearance(player, sessionID, fresh)
    local E = economy()
    if not E or not E.PlayerData or not E.Pay or not E.AddCoins then
        return nil, "economy_unavailable"
    end

    local total = fresh.total or 0
    local backup = Applier.snapshot(player)

    -- Step 1: Apply & verify appearance first so failed writes never touch Winter Coins.
    local applyOk, applyResult = pcall(Applier.apply, player, fresh.target, fresh.changes)
    if not applyOk then
        print("[WinterHomeAppearance] apply failed session=" .. tostring(sessionID) .. " err=" .. tostring(applyResult))
        local restoreOk, restored = pcall(Applier.restore, player, backup, fresh.changes)
        if not restoreOk or not restored then
            print("[WinterHomeAppearance] CRITICAL restore incomplete session=" .. tostring(sessionID) .. " detail=" .. tostring(restored))
        end
        return nil, "apply_failed"
    end

    -- Step 2: Charge Winter Coins (only if total > 0).
    if total > 0 then
        local balanceBefore = readBalance(player)
        if balanceBefore == nil then
            pcall(Applier.restore, player, backup, fresh.changes)
            return nil, "economy_unavailable"
        end
        if balanceBefore < total then
            pcall(Applier.restore, player, backup, fresh.changes)
            return nil, "insufficient"
        end

        local payOk, paid = pcall(E.Pay, player, total)
        if not payOk or not paid then
            print("[WinterHomeAppearance] payment failed session=" .. tostring(sessionID) .. " ok=" .. tostring(payOk) .. " paid=" .. tostring(paid))
            local restoreOk, restored = pcall(Applier.restore, player, backup, fresh.changes)
            if not restoreOk or not restored then
                print("[WinterHomeAppearance] CRITICAL restore incomplete after pay fail session=" .. tostring(sessionID) .. " detail=" .. tostring(restored))
            end
            -- If E.Pay threw after deducting data.coins (e.g. inside Transmit), refund the exact delta.
            local balanceAfter = readBalance(player)
            if balanceAfter ~= nil and balanceAfter < balanceBefore then
                local delta = balanceBefore - balanceAfter
                local refundOk, refundErr = pcall(E.AddCoins, player, delta)
                if not refundOk then
                    print("[WinterHomeAppearance] CRITICAL refund failed session=" .. tostring(sessionID) .. " delta=" .. tostring(delta) .. " err=" .. tostring(refundErr))
                elseif E.SendPlayerState then
                    pcall(E.SendPlayerState, player)
                end
            end
            return nil, (payOk and "insufficient") or "economy_unavailable"
        end
    end

    -- Step 3: Transaction committed! Finalize timers, model broadcast, ledger, balance & voice sync.
    pcall(Applier.finalize, player, applyResult)
    pcall(function()
        local bridge = require "MewrenActivity/MAC_HandbookBridge"
        if bridge and type(bridge.emit) == "function" then
            bridge.emit("appearance", player, "APPEARANCE_CHANGED", { paid = total })
        end
    end)

    if total > 0 then
        if E.RecordPlayerFlow then
            pcall(E.RecordPlayerFlow, player, "out", "appearance", "WinterHomeAppearance", countChanges(fresh.changes), total, {
                label = L.text("IGUI_WHAppearance_FlowLabel"),
                labelKey = "IGUI_WHAppearance_FlowLabel",
            })
        end
        if E.SendPlayerState then
            pcall(E.SendPlayerState, player)
        end
    end

    if applyResult and applyResult.voiceChanged and applyResult.voice then
        pcall(broadcastVoiceSync, player, applyResult.voice)
    end

    local newBalance = readBalance(player) or 0
    return {
        paid = total,
        balance = newBalance,
        changes = fresh.changes,
        applied = applyResult.applied,
        visualChanged = applyResult.visualChanged == true,
        voiceChanged = applyResult.voiceChanged == true,
    }
end

local auth = A.new({
    key = function(p) return p:getUsername() end,
    onlineID = function(p) return p.getOnlineID and p:getOnlineID() or -1 end,
    isDead = function(p) return p:isDead() end,
    uuid = getRandomUUID,
    now = getTimestampMs,
    sessionTTLMs = Config.SESSION_TTL_MS,
    read = M.read,
    equal = M.equal,
    quote = M.quote,
    delta = M.delta,
    prices = Config.GetPrices,
    catalog = function(p) return M.catalog(p:isFemale(), p:getDescriptor()) end,
    balance = readBalance,
    authorize = function(p, args, s)
        if args.npcID ~= s.npcID or args.actionID ~= s.actionID then return false end
        if type(args.ticket) ~= "string" or #args.ticket == 0 or #args.ticket > 128 then return false end
        if not N.Server or not N.Server.Authorize then return false end
        local ctx = N.Server.Authorize(p, args.npcID, args.actionID, args.ticket)
        return ctx ~= nil and ctx.action ~= nil and ctx.action.service == M.SERVICE
    end,
    commit = commitAppearance,
})

S.Authority = auth
S.CommitAppearance = commitAppearance

local registered = false
function S.Register()
    if registered then return end
    if type(N) ~= "table" or type(N.RegisterService) ~= "function" then return end
    N.RegisterService(M.SERVICE, {
        label = L.text("IGUI_WHAppearance_ServiceLabel"),
        actionID = M.ACTION,
        onOpen = function(player, def, action)
            if not player or player:isDead() then error("player_dead") end
            local coins = readBalance(player)
            if coins == nil then error("economy_unavailable") end
            local session, why = auth:open(player, def.id, action.id)
            if not session then error(why or "service_error") end
            return {
                view = M.VIEW,
                data = {
                    session = session.id,
                    base = session.base,
                    prices = Config.GetPrices(),
                    balance = coins,
                    isAdmin = N.Admin(player) == true,
                },
            }
        end,
    })
    registered = true
    print("[WinterHomeAppearance] NPC service registered: " .. M.SERVICE)
end

function S.Receive(module, cmd, player, args)
    if module ~= M.MODULE or not registered or not player or type(args) ~= "table" then return end

    if cmd == "cancel" then
        auth:cancel(player, args)
        return
    end

    if cmd == "setPrices" or cmd == "resetPrices" then
        if not N.Admin(player) then
            sendToPlayer(player, "adminResult", { ok = false, error = "admin_required", request = args.request })
            return
        end
        local updated, err
        if cmd == "resetPrices" then
            updated = Config.ResetPrices()
        else
            updated, err = Config.SetPrices(args.prices)
        end
        if not updated then
            sendToPlayer(player, "adminResult", { ok = false, error = err or "invalid_price", request = args.request })
            return
        end
        sendToPlayer(player, "adminResult", { ok = true, prices = updated, request = args.request })
        return
    end

    if cmd ~= "quote" and cmd ~= "confirm" then return end
    if player:isDead() then
        sendToPlayer(player, "result", {
            cmd = cmd,
            session = args.session,
            request = args.request,
            ok = false,
            error = "player_dead",
        })
        return
    end

    local ok, result, why, extra = pcall(function()
        if cmd == "quote" then
            return auth:quote(player, args)
        end
        return auth:confirm(player, args)
    end)

    if not ok then
        print("[WinterHomeAppearance] command failed cmd=" .. tostring(cmd) .. " err=" .. tostring(result))
        sendToPlayer(player, "result", {
            cmd = cmd,
            session = args.session,
            request = args.request,
            ok = false,
            error = "service_error",
        })
        return
    end

    sendToPlayer(player, "result", {
        cmd = cmd,
        session = args.session,
        request = args.request,
        ok = result ~= nil,
        data = result,
        error = why,
        extra = extra,
    })
end

if Events and Events.OnServerStarted then
    Events.OnServerStarted.Add(S.Register)
end
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        if not isServer() then S.Register() end
    end)
end
if Events and Events.OnClientCommand then
    Events.OnClientCommand.Add(S.Receive)
end

return S
