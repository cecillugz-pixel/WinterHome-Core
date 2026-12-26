-- Knox Gamble: the server side of table games (blackjack for now).
-- The server holds the deck and every hand, takes and pays cash, and keeps
-- a bet safe if the game closes mid-hand (refunded next time).

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"

local E = require "MewrenCasino/Accounts"
local R = require "MewrenCasino/Rooms"
local KG = KnoxGamble
KG.Server = KG.Server or {}
local S = KG.Server



-- Legacy GlobalModData 'KnoxGamble' retired; casino accounts persist via ModStorage.
-- Table session scratchpad (escrow/boardGames/mahjong/poker) lives in memory only (R16).
local runtimeStore = { escrow = {}, boardGames = {}, mahjong = {}, poker = {} }
local function store() return runtimeStore end

local function keyOf(player) return tostring(player:getUsername()) end

local function reply(player, command, args)
    args=args or {};R.decorate(player,command,args)
    if isServer() then
        sendServerCommand(player, KG.MODULE, command, args or {})
    elseif KG.Client and KG.Client.onCommand then
        KG.Client.onCommand(command, args or {})
    end
end

local function random(n) return ZombRand(n) + 1 end

---------------------------------------------------------------------------
-- Cash in the player's inventory (bags included; never equipped items)
---------------------------------------------------------------------------





local function removeItem(item)
    local container = item:getContainer()
    if not container then return end
    container:Remove(item)
    if isServer() then pcall(function() sendRemoveItemFromContainer(container, item) end) end
end

local function giveItem(player, fullType)
    local ok, item = pcall(function() return instanceItem(fullType) end)
    if not ok or not item then return false end
    local inventory = player:getInventory()
    if not pcall(function() inventory:AddItem(item) end) then return false end
    if isServer() then pcall(function() sendAddItemToContainer(inventory, item) end) end
    return true
end

-- Adds `count` items in one go (falls back to one at a time).
local function giveItems(player, fullType, count)
    if count <= 0 then return end
    local inventory = player:getInventory()
    local ok, added = pcall(function() return inventory:AddItems(fullType, count) end)
    if ok and added then
        if isServer() then pcall(function() sendAddItemsToContainer(inventory, added) end) end
        return
    end
    for _ = 1, count do giveItem(player, fullType) end
end

-- How much more weight the player can carry (huge with unlimited carry).
local function freeWeight(player)
    local ok, free = pcall(function()
        local inventory = player:getInventory()
        return inventory:getMaxWeight() - inventory:getCapacityWeight()
    end)
    return ok and free or 1e9
end

-- Pays `amount`: in cash as far as the player can carry it, the rest in
-- light casino plaques ($10,000 / $1,000; anything under $1,000 stays cash).
-- Returns how much was paid in plaques.


-- Pays the whole thousands of `amount` in plaques ($10,000 first, then $1,000) and the rest as
-- cash (big prizes as a few plaques, not a pile of bundles). Returns how much was paid in plaques.


-- Knox Rewards card: a settled cash bet and what it paid back (KnoxGamble_RewardsServer). Called after
-- the payout; an error here is logged and never touches the money.


-- Plaques the player is carrying: total value and the items.


-- Why money couldn't be taken: cash games turned off, or `why` (not enough on you).
function S.noCash(why)
    do
return why
end
    return KG.M("IGUI_KnoxGamble_Common_CashOff")
end

-- Takes `amount` dollars: loose bills first, then bundles (change given back).


function S.cashOf(player) local a=E.account(player);return a and E.total(a) or 0 end
function S.plaquesOf(player) return 0,{} end
function S.rewards(player,staked,returned,game) end -- points settle via provenance receipts, once only
function S.cashInPlaques(player) return getText("IGUI_MewrenCasino_Local_0039") end
function S.giveCash() error(getText("IGUI_MewrenCasino_Local_0040")) end
function S.takeCash() error(getText("IGUI_MewrenCasino_Local_0041")) end
---------------------------------------------------------------------------
-- The table: a card deck on a surface near the player
---------------------------------------------------------------------------

local function deckOnSquare(square)
    if not square then return nil end
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if item and item:getFullType() == KG.deckItem then return item end
    end
    return nil
end

-- Where a card game can be played: a deck lying on a table, or a Knox Gamble poker table with a
-- deck on it or on the player. Returns true and the table's square (a poker table's anchor, so any
-- tile gives the same table), or false and why.
local function tableHere(x, y, z, player)
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return false, KG.M("IGUI_KnoxGamble_Blackjack_TheDeckIsnT") end
    local square = getCell():getGridSquare(x, y, z)
    local px, py = player:getX(), player:getY()
    if KG.pokerTileOn(square) then
        local t = KG.pokerTableAt(square)
        if not t then return false, KG.M("IGUI_KnoxGamble_Table_NotWhole") end
        local dx, dy = KG.pokerTableDistance(t, px, py)
        if dx > 2 or dy > 2 or math.floor(player:getZ()) ~= t.z then return false, KG.M("IGUI_KnoxGamble_Blackjack_YouNeedToBe") end
        return true, nil, t.x, t.y, t.z
    end
    if not KG.gameTableSquare(square) then return false, KG.M("IGUI_KnoxGamble_Blackjack_TheDeckIsnT") end
    if math.abs(px - (x + 0.5)) > 2.5 or math.abs(py - (y + 0.5)) > 2.5 or math.floor(player:getZ()) ~= z then
        return false, KG.M("IGUI_KnoxGamble_Blackjack_YouNeedToBe")
    end
    return true, nil, x, y, z
end

-- The games S.inAnyGame names, as text for the player ("You're already playing %1.").
S.GAME_NAMES = {
    blackjack = "IGUI_KnoxGamble_Game_Blackjack", ["three card poker"] = "IGUI_KnoxGamble_Game_ThreeCardPoker",
    ["Texas Hold'em"] = "IGUI_KnoxGamble_Game_TexasHoldEm", roulette = "IGUI_KnoxGamble_Game_Roulette",
    ["the slot machine"] = "IGUI_KnoxGamble_Game_SlotMachine", darts = "IGUI_KnoxGamble_Game_Darts",
    checkers = "IGUI_KnoxGamble_Game_Checkers",
    chess = "IGUI_KnoxGamble_Game_Chess", mahjong = "IGUI_KnoxGamble_Game_Mahjong", craps = "IGUI_KnoxGamble_Game_Craps",
}
function S.alreadyPlaying(other)
    local key = S.GAME_NAMES[other]
    return KG.M("IGUI_KnoxGamble_Blackjack_YouReAlreadyPlaying", key and KG.M(key) or other)
end

-- A bet left over from a game that closed mid-hand goes back to its owner.
function S.inAnyGame(player)
    local key = keyOf(player)
    if KG.BoardServer and KG.BoardServer.has(key) then return KG.BoardServer.gameOf(key) or "checkers" end
    if KG.BlackjackServer and KG.BlackjackServer.has(key) then return "blackjack" end
    if KG.ThreeCardServer and KG.ThreeCardServer.has(key) then return "three card poker" end
    if KG.PokerServer and KG.PokerServer.seatOf(key) then return "Texas Hold'em" end
    if KG.RouletteServer and KG.RouletteServer.has(key) then return "roulette" end
    if KG.SlotServer and KG.SlotServer.has(key) then return "the slot machine" end
    if KG.DartServer and KG.DartServer.has(key) then return "darts" end
    if KG.MahjongServer and KG.MahjongServer.has(key) then return "mahjong" end
    if KG.CrapsServer and KG.CrapsServer.has(key) then return "craps" end
    return nil
end

local function refundLeftover(player)
    -- Startup recovery already refunded source-aware holds. Live sessions must keep their escrow.
end

-- Shared with the other game servers.
S.store, S.keyOf, S.reply, S.random, S.tableHere = store, keyOf, reply, random, tableHere
S.refundLeftover = refundLeftover
S.removeItem = removeItem     -- the Knox Rewards account (ATM deposits)

-- For tests: forget every open table, as if the game had closed.
function S.forgetSessions() if KG.BlackjackServer then KG.BlackjackServer.forget() end end

function S.handle(player, command, args)
    if not player then return end
    if not E.id(player) then return end
    E.recover(player)
    local account=E.account(player)
    if account.activeName and account.activeName~=player:getUsername() then
        local old=E.player(account.activeName)
        if old and S.inAnyGame(old) then return S.reply(player,"bjNotice",{message=getText("IGUI_MewrenCasino_Local_0042")}) end
    end
    account.activeName=player:getUsername()
    KG.applySandbox()                  -- the server's settings, as they are now
    args = args or {}
    local a=E.account(player)
    if isServer() then
    if command=="hello" then
        a.gameEpoch=a.gameEpoch or E.uid("game");a.gameSeq=a.gameSeq or 0
        MewrenCasino.emit(player,"Mewren_Casino","GameToken",{epoch=a.gameEpoch,seq=a.gameSeq})
    else
        if args.mcEpoch~=a.gameEpoch or not a.gameEpoch then
            a.gameEpoch=a.gameEpoch or E.uid("game");a.gameSeq=a.gameSeq or 0
            MewrenCasino.emit(player,"Mewren_Casino","GameToken",{epoch=a.gameEpoch,seq=a.gameSeq})
            MewrenCasino.emit(player,"Mewren_Casino","GameRetry",{epoch=args.mcEpoch,seq=args.mcSeq})
            return
        end
        local seq=tonumber(args.mcSeq)
        if not E.integer(seq,1,2000000000) then
            return S.reply(player,"gameError",{key="IGUI_MewrenCasino_GameSessionError"})
        end
        if seq<=(a.gameSeq or 0) then
            MewrenCasino.emit(player,"Mewren_Casino","GameAck",{epoch=a.gameEpoch,seq=seq});return
        end
        -- Native commands are ordered. A gap must not permanently disable all games.
        a.gameSeq=seq
    end
    end
    if command == "hello" then
        refundLeftover(player)



        return
    end
    if not R.guard(player,command,args) then return end
    if R.handleReady(player,command,args) then return end
    if string.sub(command, 1, 3) == "tc_" and KG.ThreeCardServer then return KG.ThreeCardServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "pk_" and KG.PokerServer then return KG.PokerServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "rl_" and KG.RouletteServer then return KG.RouletteServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "sl_" and KG.SlotServer then return KG.SlotServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "dt_" and KG.DartServer then return KG.DartServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "bg_" and KG.BoardServer then return KG.BoardServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "sc_" and KG.TicketServer then return KG.TicketServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "rw_" and KG.RewardsServer then return KG.RewardsServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "mj_" and KG.MahjongServer then return KG.MahjongServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "pw_" and KG.WheelServer then return KG.WheelServer.handle(player, command, args) end
    if string.sub(command, 1, 3) == "cr_" and KG.CrapsServer then return KG.CrapsServer.handle(player, command, args) end
    if string.sub(command,1,3)=="bj_" then
        require "MewrenCasino/HouseCards"
        return KG.BlackjackServer.handle(player,command,args)
    end
end

local function onClientCommand(module, command, player, args)
    if module ~= KG.MODULE then return end
    -- (multiplayer delivers an empty table as nil)
    if type(args) ~= "table" then args = {} end
    local ok, err = pcall(S.handle, player, command, args)
    if not ok then
        print("[KnoxGamble] Error in "..tostring(command)..": "..tostring(err))
        S.reply(player,"gameError",{key="IGUI_MewrenCasino_GameServerError"})
    end
    if args.mcSeq then MewrenCasino.emit(player,"Mewren_Casino","GameAck",{epoch=args.mcEpoch,seq=args.mcSeq}) end
end
Events.OnClientCommand.Add(onClientCommand)
