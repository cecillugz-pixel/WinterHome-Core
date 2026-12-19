-- Knox Gamble: the slot machine (server side).
-- Stand at a powered slot machine and pull. Each pull is one call: check, take the bet,
-- spin the 3 reels here, pay, reply. Nothing is held between calls. The machine is
-- reserved for one player while their window is open; its progressive jackpot lives on the
-- machine itself (its mod data), so it's kept with the save and moves with the machine.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Slots"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Quest=require "MewrenCasino/QuestBridge"
local KG = KnoxGamble
local S = KG.Server
local SL = KG.Slots
KG.SlotServer = KG.SlotServer or {}
local SS = KG.SlotServer

local sessions = {}   -- [username] = { x, y, z, mode, chips, funJackpot }
local inUse = {}      -- [machine key] = username

function SS.has(key) return sessions[key] ~= nil end
function SS.forget() sessions, inUse = {}, {} end

local function machineKey(x, y, z) return x .. "," .. y .. "," .. z end

local function online(username) return E.player(username) end

local function near(session, player)
    if not player or player:isDead() or math.floor(player:getZ()) ~= session.z then return false end
    local dx, dy = player:getX() - (session.x + 0.5), player:getY() - (session.y + 0.5)
    return math.sqrt(dx * dx + dy * dy) <= SL.REACH
end

-- The machine and its square (nil if it's gone).
local function machine(session)
    local square = getCell():getGridSquare(session.x, session.y, session.z)
    return SL.machineOn(square), square
end

local function jackpotOf(object)
    local data = object:getModData()
    return tonumber(data.kgJackpot) or SL.JACKPOT_SEED
end

local function view(player, session, message, result)
    local object = machine(session)
    S.reply(player, "slState", {
        mode = session.mode, chips = session.chips, cash = S.cashOf(player), plaques = S.plaquesOf(player),
        jackpot = (object and jackpotOf(object) or SL.JACKPOT_SEED) or session.funJackpot,
        message = message, result = result,
    })
end

local function release(username)
    local session = sessions[username]
    if session then
        local key = machineKey(session.x, session.y, session.z)
        if inUse[key] == username then inUse[key] = nil end
    end
    sessions[username] = nil
end

local ACTIONS = {}

function ACTIONS.open(player, session, args)
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    local square = x and getCell():getGridSquare(x, y, z)
    if not SL.machineOn(square) then return S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_TheSlotMachineIsn") }) end
    local username = S.keyOf(player)
    session = { x = x, y = y, z = z, mode = "cash", chips = KG.funStack, funJackpot = SL.JACKPOT_SEED }
    if not near(session, player) then return S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_StandAtTheSlot") }) end
    local key = machineKey(x, y, z)
    if inUse[key] and inUse[key] ~= username and sessions[inUse[key]] then
        return S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_SomeoneIsAlreadyPlaying") })
    end
    if not SL.powered(square) then return S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_TheMachineIsDark") }) end
    sessions[username], inUse[key] = session, username
    view(player, session, KG.M("IGUI_KnoxGamble_Slots_PickABetAnd"))
end



function ACTIONS.spin(player, session, args)
    local bet = math.floor(tonumber(args.bet) or 0)
    if bet < 1 or bet > SL.MAX_BET then return view(player, session, KG.M("IGUI_KnoxGamble_Slots_BetsAre1To", KG.money(SL.MAX_BET))) end
    if not near(session, player) then return view(player, session, KG.M("IGUI_KnoxGamble_Slots_StandAtTheSlot")) end
    local object, square = machine(session)
    if not object then
        release(S.keyOf(player))
        return S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_TheSlotMachineIs") })
    end
    if not SL.powered(square) then return view(player, session, KG.M("IGUI_KnoxGamble_Slots_TheMachineWentDark")) end
    do
if not E.hold(player,bet,"slots") then return view(player, session, S.noCash(KG.M("IGUI_KnoxGamble_Roulette_YouDonTHave2"))) end
end
    local questRound=E.account(player).holds["slots:main"].id
    local stops = { S.random(22), S.random(22), S.random(22) }
    local jackpotBefore = jackpotOf(object) or session.funJackpot
    local symbols, won, hit, jackpotAfter = SL.settle(stops, bet, jackpotBefore)
    -- the jackpot changes in this same call, before anything is paid
    do
object:getModData().kgJackpot = jackpotAfter
        if isServer() and object.transmitModData then pcall(function() object:transmitModData() end) end
end
    local result = { stops = stops, symbols = symbols, bet = bet, won = won, jackpot = hit or nil }
    if won > 0 then
        do
result.inPlaques = 0
end
    end
    do
S.rewards(player, bet, won, "slots", hit)
end
    if hit then
        print("[KnoxGamble] Slot jackpot: " .. S.keyOf(player) .. " won " .. won)
    end
    E.house(player,"slots",won)
    if bet and bet > 0 then Quest.record(player,"CASINO_ROUND_SETTLED",{game="slots",bet=bet,returned=won},1,questRound) end
    view(player, session, nil, result)
end



function ACTIONS.leave(player, session)
    release(S.keyOf(player))
    S.reply(player, "slClosed", {})
end

local function _whHasAny(t)
    if type(t) ~= "table" then return false end
    for _ in pairs(t) do return true end
    return false
end
local _whTickFn
local function _whWakeTick()
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakeTask) == "function" then
        rt.wakeTask("kg_slots", 1000, _whTickFn)
    end
end
function SS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    local action = ACTIONS[name]
    if not action then return end
    args = args or {}
    if name == "open" then
        local other = S.inAnyGame(player)
        if other and other ~= "the slot machine" then return S.reply(player, "slClosed", { message = S.alreadyPlaying(other) }) end
        release(S.keyOf(player))
        S.refundLeftover(player)
        return action(player, nil, args)
    end
    local session = sessions[S.keyOf(player)]
    if not session then return S.reply(player, "slClosed", {}) end
    return action(player, session, args)
end

-- Every second or so: free machines whose player has gone (offline, dead, walked away).
local last = 0
function SS.tick()
    local now = getTimestampMs()
    if now - last < 1000 then return end
    last = now
    for username, session in pairs(sessions) do
        local player = online(username)
        if not player or player:isDead() then
            release(username)
        elseif not near(session, player) then
            session.awaySince = session.awaySince or now
            if now - session.awaySince > 30000 then
                release(username)
                S.reply(player, "slClosed", { message = KG.M("IGUI_KnoxGamble_Slots_YouLeftTheSlot") })
            end
        else
            session.awaySince = nil
        end
    end
end

_whTickFn = function()
    local ok, err = pcall(SS.tick)
    if not ok then print("[KnoxGamble] Slot machine error: " .. tostring(err)) end
    if not _whHasAny(sessions) then last = 0; return false end
end
