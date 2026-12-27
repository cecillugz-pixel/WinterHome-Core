-- Knox Gamble: craps (server side), shared per table. See docs/plan-craps.md (and its review section).
--
-- Everyone at a table bets on the same rolls; the shooter (a person or a computer player) throws. Bets
-- stay up across rolls, so the money is held in craps' own mod data, never the shared escrow:
--   ModData "KnoxGamble_Craps".held[username] = { point, bets = { { kind, n, amount, odds } } } (cash bets
--   only, saved after every change) and .owed[username] = winnings not yet paid.
-- A roll: the dice are decided and the roll counted, every bet settled on a snapshot, winnings added to
-- owed and the new bets saved, all before anything is paid; then owed is paid to whoever is here, then
-- everyone hears about it. A crash or quit loses only the table: on the next login the saved bets with a
-- number are finished with server rolls and the rest come back at their stake. Leaving with Pass/Come bets
-- that have a number: they ride on (you're a "rider") and are settled as the table rolls; winnings are paid
-- in hand if you're online, else at your next login.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Craps"
require "KnoxGamble/KG_CrapsLayout"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local CR = KG.Craps
KG.CrapsServer = KG.CrapsServer or {}
local CS = KG.CrapsServer

CS.REACH = 2.0
CS.RESULTS_MS = 2600          -- the dice tumble, then the result shows
CS.COMPUTER_MS = 2500         -- a computer shooter's pause once everyone's ready
CS.RIDER_MS = 900             -- with only riders left, the table rolls on by itself
CS.AWAY_MS = 60000            -- away from the table this long: you leave it
CS.PAUSE_MS = 120000          -- a stalled client cannot hold other players indefinitely
CS.MAX_PEOPLE = 6
CS.MAX_BETS = 30
CS.HISTORY = 12
local BOT_NAMES = { "Doc", "Marla", "Hank", "Sully", "Rosa", "Big Earl", "Tess", "Lucky Ray", "Vern", "June" }

local tables = Rooms.bucket("cr")             -- [key] = table
local members = Rooms.index("cr")            -- [username] = key (people at a table)
local riders = {}             -- [username] = key (left a table with bets still riding)

local function now() return getTimestampMs() end
local function empty(t) for _ in pairs(t) do return false end return true end      -- (Kahlua has no next())

function CS.has(username) return members[username] ~= nil end
function CS.tables() return tables end
function CS.forget() Rooms.reset("cr");riders={} end

local WH_Storage = require "Core/WH_Storage"
local crapsData = nil
local function isCrapsLocked(tbl)
    if tbl and tbl.frozen then
        return true, tbl.frozenReason or "craps_table_frozen"
    end
    if type(WH_Storage.getPersistentLock) == "function" then
        local locked, reason = WH_Storage.getPersistentLock("casino", "craps")
        if locked then
            if tbl then
                tbl.frozen = true
                tbl.frozenReason = reason or "craps_persisted_lock"
            end
            return true, reason or "craps_persisted_lock"
        end
    end
    return false, nil
end
local function persistCraps()
    if not crapsData then return true end
    local locked, lockReason = isCrapsLocked(nil)
    if locked then
        print("[KnoxGamble] Craps save blocked by recovery lock: " .. tostring(lockReason))
        return false, "persisted_lock:" .. tostring(lockReason)
    end
    local ok, err = WH_Storage.saveDualSlot("casino", "craps", crapsData, false, { skipReadBack = true })
    if not ok then
        print("[KnoxGamble] Craps CRITICAL save failed: " .. tostring(err))
        return false, err
    end
    return true
end
local function store()
    if crapsData then return crapsData end
    local row, err, meta = WH_Storage.loadDualSlot("casino", "craps")
    if err then error("[KnoxGamble] Craps ModStorage load failed: " .. tostring(err)) end
    if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
        error("[KnoxGamble] Craps ModStorage locked: " .. tostring(meta.lockReason or "ab_slot_corrupt"))
    end
    if type(row) == "table" then
        crapsData = row
    else
        local loaded, srcTag, dErr = WH_Storage.loadDomainTable("casino", "craps_legacy_probe", "KnoxGamble_Craps", function()
            return { held = {}, owed = {} }
        end)
        if dErr then error("[KnoxGamble] Craps legacy load failed: " .. tostring(dErr)) end
        crapsData = type(loaded) == "table" and loaded or { held = {}, owed = {} }
        crapsData.held = crapsData.held or {}
        crapsData.owed = crapsData.owed or {}
        if srcTag == "legacy_gmd" then
            local okS, sErr = WH_Storage.saveDualSlot("casino", "craps", crapsData, true)
            if not okS then crapsData = nil; error("[KnoxGamble] Craps migrate failed: " .. tostring(sErr)) end
        end
    end
    crapsData.held = crapsData.held or {}
    crapsData.owed = crapsData.owed or {}
    return crapsData
end
CS.store = store
CS.persistStore = persistCraps
CS.isLocked = isCrapsLocked
function CS.resetStoreForTest()
    crapsData = nil
    if type(WH_Storage.invalidatePersistentLockCache) == "function" then
        WH_Storage.invalidatePersistentLockCache("casino", "craps")
    end
end
if Events and Events.OnSave then
    Events.OnSave.Add(function()
        if isCrapsLocked(nil) then return end
        persistCraps()
    end)
end

local function online(username) return E.player(username) end

local function safely(what, f)
    local ok, err = pcall(f)
    if not ok then print("[KnoxGamble] Craps (" .. what .. "): " .. tostring(err)) end
end

local function copyBet(b) return { kind = b.kind, n = b.n, amount = b.amount, odds = b.odds, mcKey=b.mcKey, mcOdds=b.mcOdds, ax = b.ax, ay = b.ay } end

-- Where a bet's chips were put (layout picture coordinates), kept inside its spot; nil = the usual place.
local function chipSpot(bet, ax, ay)
    local r = KG.CrapsLayout and KG.CrapsLayout.spots[CR.spotOf(bet)]
    ax, ay = tonumber(ax), tonumber(ay)
    if not (r and ax and ay) or ax ~= ax or ay ~= ay then return nil, nil end
    local m = 28                                    -- a chip's half width in picture pixels
    local x = math.max(r[1] + m, math.min(r[3] - m, ax))
    local y = math.max(r[2] + m, math.min(r[4] - m * 0.6, ay))
    return math.floor(x), math.floor(y)
end
local function copyBets(bets)
    local out = {}
    for i, b in ipairs(bets or {}) do out[i] = copyBet(b) end
    return out
end
local function onTable(bets)
    local total = 0
    for _, b in ipairs(bets) do total = total + b.amount + (b.odds or 0) end
    return total
end

-- Persists casino accounts + craps held bets under an ALREADY-OPEN M2 business-tx.
-- Returns: ok (bool), err (string|nil), partialCommit (bool: true when Accounts persisted to disk but Craps failed)
local function saveWithinTx(tbl, username, p)
    local okAcc, accErr = E.saveDb()
    if not okAcc then
        print("[KnoxGamble] Craps account persist failed for " .. tostring(username) .. ": " .. tostring(accErr))
        return false, accErr, false
    end
    local held = store().held
    local prevHeld = held[username]
    if #p.bets > 0 then
        held[username] = { point = tbl.point, key = tbl.key, bets = copyBets(p.bets) }
    else
        held[username] = nil
    end
    local okCraps, crapsErr = persistCraps()
    if not okCraps then
        held[username] = prevHeld
        -- P0-03: Accounts already persisted to disk while Craps failed -> persist recovery lock on casino/craps!
        pcall(WH_Storage.setPersistentLock, "casino", "craps", "craps_partial_commit:" .. tostring(username))
        return false, crapsErr, true
    end
    return true, nil, false
end

-- Saves a person's cash bets with M2 business-tx coupling using real WH_Storage.finishBusinessTx.
local function save(tbl, username, p)
    local txKey = "craps:" .. tostring(username)
    local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
    if not txOk then
        print("[KnoxGamble] Craps tx lock blocked save for " .. tostring(username) .. ": " .. tostring(txErr))
        return false, txErr
    end
    local okS, sErr = saveWithinTx(tbl, username, p)
    if not okS then
        WH_Storage.abortBusinessTx(txKey)
        return false, sErr
    end
    local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
    if not fOk then
        print("[KnoxGamble] Craps finishBusinessTx failed for " .. tostring(username) .. ": " .. tostring(fErr))
        return false, fErr
    end
    return true, nil
end

-- Pays what a player is owed, if they're here. Owed is cleared before paying, so an error can't pay twice
-- (it goes back to owed for the next try).
function CS.payOwed(username) return 0 end

local function addOwed(username,amount) end -- provenance settlement credits accounts directly -- provenance settlement credits accounts directly

-- Saved bets with nobody playing them (a crash, a quit, a table that's gone): bets with a number are
-- finished with server rolls, the rest come back at their stake. Everything goes to owed.
local function finishHeld(username,held)
    local a=E.byName(username);if not a then return 0 end
    local total=0
    for _,bet in ipairs(held.bets or {}) do
        for _,key in ipairs({bet.mcKey,bet.mcOdds}) do
            if key and a.holds["craps:"..key] then total=total+E.total(a.holds["craps:"..key]);E.refund(a,"craps:"..key) end
        end
    end
    return total
end

-- On "hello" / opening any game: saved bets nobody is playing are finished, and what's owed is paid.
function CS.refund(player)
    local locked, lockReason = isCrapsLocked(nil)
    if locked then
        print("[KnoxGamble] Craps refund blocked by recovery lock: " .. tostring(lockReason))
        return
    end
    local username = S.keyOf(player)
    local data = store()
    local held = data.held[username]
    if held and not members[username] and not riders[username] then
        local txKey = "craps:" .. tostring(username)
        local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
        if not txOk then
            print("[KnoxGamble] Craps refund blocked by tx lock for " .. tostring(username) .. ": " .. tostring(txErr))
            return
        end
        local back = finishHeld(username, held)
        local okAcc, accErr = E.saveDb()
        if not okAcc then
            WH_Storage.abortBusinessTx(txKey)
            print("[KnoxGamble] Craps refund account persist failed for " .. tostring(username) .. ": " .. tostring(accErr))
            return
        end
        data.held[username] = nil
        local okCraps, crapsErr = persistCraps()
        if not okCraps then
            data.held[username] = held
            WH_Storage.abortBusinessTx(txKey)
            print("[KnoxGamble] Craps refund craps persist failed for " .. tostring(username) .. ": " .. tostring(crapsErr))
            return
        end
        local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
        if not fOk then
            print("[KnoxGamble] Craps refund finishBusinessTx failed for " .. tostring(username) .. ": " .. tostring(fErr))
            return
        end
        if back > 0 then E.push(player) end
        print("[KnoxGamble] Craps: " .. username .. "'s bets from a closed table settled for " .. back)
    end
    local paid = CS.payOwed(username)
    if paid > 0 then S.reply(player, "bjNotice", { message = KG.M("IGUI_KnoxGamble_Craps_PaidLater", KG.money(paid)) }) end
end

---------------------------------------------------------------------------
-- The table
---------------------------------------------------------------------------

local function inReach(tbl, player)
    if not player or player:isDead() or math.floor(player:getZ()) ~= tbl.z then return false end
    return CR.distance(tbl, player:getX(), player:getY()) <= CS.REACH
end

local function people(tbl)
    local n = 0
    for _ in pairs(tbl.players) do n = n + 1 end
    return n
end

-- Timers only when two or more people share the table (alone, you take your time).
local function timed(tbl) return people(tbl) >= 2 or tbl.forceTimers end

local function shooter(tbl) return tbl.seats[tbl.shooterIndex] end

-- The seats: people (in the order they came) and the computer players, round the table.
local function reseat(tbl)
    local current = shooter(tbl)
    local oldIndex = tbl.shooterIndex or 1
    local seats = {}
    for _, username in ipairs(tbl.order) do table.insert(seats, { username = username }) end
    for _, b in ipairs(tbl.bots) do table.insert(seats, { bot = b }) end
    tbl.seats = seats
    -- the shooter left: the dice go to whoever now sits in their place (the next seat round)
    tbl.shooterIndex = #seats > 0 and math.min(oldIndex, #seats) or 1
    for i, s in ipairs(seats) do
        if current and ((s.username and s.username == current.username) or (s.bot and s.bot == current.bot)) then tbl.shooterIndex = i end
    end
end

local function nextShooter(tbl)
    if #tbl.seats == 0 then return end
    tbl.shooterIndex = tbl.shooterIndex % #tbl.seats + 1
end

local function shooterName(tbl)
    local s = shooter(tbl)
    if not s then return nil end
    if s.bot then return s.bot.name end
    local p = tbl.players[s.username]
    return p and p.name or s.username
end

local function setBots(tbl)
    local count = math.max(0, math.min(4, CR.computers))
    local names = {}
    for _, p in pairs(tbl.players) do names[p.name] = true end
    local pool = {}
    for _, n in ipairs(BOT_NAMES) do if not names[n] then table.insert(pool, n) end end
    tbl.bots = {}
    for c = 1, count do
        if #pool == 0 then break end
        table.insert(tbl.bots, { name = table.remove(pool, S.random(#pool)), bets = {}, colour = 6 + c })
    end
end

-- A computer player puts pretend chips down for the next roll (never money).
local function botBets(tbl)
    for _, b in ipairs(tbl.bots) do
        local has = {}
        for _, bet in ipairs(b.bets) do has[CR.spotOf(bet)] = true end
        if tbl.point == nil and not has.pass and not has.dontpass then
            table.insert(b.bets, { kind = S.random(5) == 1 and "dontpass" or "pass", amount = 5 * S.random(4) })
        elseif tbl.point and S.random(3) == 1 then
            local n = S.random(2) == 1 and 6 or 8
            if not has["place" .. n] then table.insert(b.bets, { kind = "place", n = n, amount = 6 * S.random(3) }) end
        end
        if S.random(6) == 1 and not has.field then table.insert(b.bets, { kind = "field", amount = 5 }) end
        for _, bet in ipairs(b.bets) do
            local n = CR.numberOf(bet, tbl.point)
            if n and (bet.kind == "pass" or bet.kind == "come") and not bet.odds and S.random(2) == 1 then
                local unit = CR.oddsUnit(bet.kind, n)
                bet.odds = math.floor(bet.amount * 2 / unit) * unit
            end
        end
    end
end

-- What one person sees (fresh copies: in single player the client gets these tables as they are).
local function viewFor(tbl, username, message)
    local p = tbl.players[username]
    local player = online(username)
    local list = {}
    for _, name in ipairs(tbl.order) do
        local q = tbl.players[name]
        table.insert(list, { name = q.name, colour = q.colour, me = name == username or nil, ready = q.ready, mode = q.mode, bets = copyBets(q.bets) })
    end
    for _, r in pairs(tbl.riding) do table.insert(list, { name = r.name, colour = r.colour, rider = true, bets = copyBets(r.bets) }) end
    for _, b in ipairs(tbl.bots) do table.insert(list, { name = b.name, colour = b.colour, ai = true, bets = copyBets(b.bets) }) end
    local s = shooter(tbl)
    return {
        mode = p.mode, chips = p.chips, cash = player and S.cashOf(player) or 0, plaques = player and S.plaquesOf(player) or 0,
        bets = copyBets(p.bets), point = tbl.point, roll = tbl.roll, phase = tbl.phase, history = { unpack(tbl.history) },
        dice = tbl.dice and { tbl.dice[1], tbl.dice[2] } or nil, shooter = shooterName(tbl),
        youShoot = s and s.username == username or nil, ready = p.ready, allReady=Rooms.allReady(tbl,1), humans=#tbl.order, players = list, limit = KG.maxBet,
        timeLeft = (tbl.deadline and timed(tbl)) and math.max(0, math.ceil((tbl.deadline - now()) / 1000)) or nil,
        paused = tbl.pausedBy, message = message, result = tbl.lastResults and tbl.lastResults[username] or nil,
        sevenOut = tbl.lastSevenOut, colour = p.colour,
    }
end

local function broadcast(tbl, message, messages)
    tbl.mcBroadcast=broadcast
    for _, username in ipairs(tbl.order) do
        local player = online(username)
        if player then S.reply(player, "crState", viewFor(tbl, username, (messages and messages[username]) or message)) end
    end
end

local function startBetting(tbl)
    if isDebugEnabled and isDebugEnabled() then print("[KnoxGamble] Craps " .. tbl.key .. ": bets open for roll " .. (tbl.roll + 1)) end
    tbl.phase = "betting"
    tbl.deadline = now() + CR.rollSeconds * 1000
    tbl.botAt = nil
    for _, p in pairs(tbl.players) do p.ready = false end
    safely("bots", function() botBets(tbl) end)
end

-- Throws the dice: decided, counted and settled before anything is paid (a snapshot of every bet).
local function roll(tbl)
    if tbl.phase ~= "betting" or isCrapsLocked(tbl) then return end
    Rooms.begin(tbl,true)
    local d1, d2 = S.random(6), S.random(6)
    local point = tbl.point
    local prevPhase, prevRoll, prevDice = tbl.phase, tbl.roll, tbl.dice
    local prevResultsUntil, prevDeadline = tbl.resultsUntil, tbl.deadline
    local prevPoint, prevLastSevenOut = tbl.point, tbl.lastSevenOut
    local newPoint, sevenOut = CR.nextPoint(point, d1 + d2)
    -- Keep tbl.point updated during saveWithinTx snapshot, but only finalize phase/history after commit!
    tbl.point = newPoint
    local results, rewards, pushList = {}, {}, {}
    local hadPartialCommit = false
    -- people and riders: their real bets
    local function settleOne(username, p, isRider)
        -- P0-04: Acquire M2 business-tx lock BEFORE any asset mutation (E.crapsResult / E.mergeHolds / p.bets).
        local txKey = "craps:" .. tostring(username)
        local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
        if not txOk then
            print("[KnoxGamble] Craps settle blocked by tx lock for " .. tostring(username) .. ": " .. tostring(txErr))
            return false
        end
        local prevBets = copyBets(p.bets)
        local up, res = CR.settle(copyBets(p.bets), d1, d2, point)
        local back, net, counted, countedBack = 0, 0, 0, 0
        for _, r in ipairs(res) do
            -- P0-03: Defer client E.push until AFTER both ledgers commit cleanly!
            E.crapsResult(username, r, point, true)
            if r.outcome == "move" then r.bet.ax, r.bet.ay = nil, nil end      -- moved to its number: the usual place there
            back = back + r.back
            local odds = r.bet.odds or 0
            if r.outcome == "win" then
                net = net + r.win
                counted = counted + r.bet.amount
                -- the flat bet's own return (odds never count toward the Rewards card)
                local flatWin = r.win
                if odds > 0 and (r.bet.kind == "pass" or r.bet.kind == "come" or r.bet.kind == "dontpass" or r.bet.kind == "dontcome") then flatWin = r.bet.amount end
                countedBack = countedBack + r.bet.amount + flatWin
            elseif r.outcome == "lose" then
                net = net - r.bet.amount - odds + (r.back or 0)
                counted = counted + r.bet.amount
            end
        end
        -- merge Come / Don't Come bets that moved onto a number someone already has
        local merged, byKey = {}, {}
        for _, b in ipairs(up) do
            local key = b.kind .. ":" .. tostring(b.n)
            if (b.kind == "come" or b.kind == "dontcome") and b.n and byKey[key] then
                E.mergeHolds(username,"craps",byKey[key].mcKey,b.mcKey)
                E.mergeHolds(username,"craps",byKey[key].mcOdds,b.mcOdds)
                byKey[key].amount = byKey[key].amount + b.amount
                byKey[key].odds = ((byKey[key].odds or 0) + (b.odds or 0))
                if byKey[key].odds == 0 then byKey[key].odds = nil end
            else
                byKey[key] = b
                table.insert(merged, b)
            end
        end
        p.bets = merged
        addOwed(username, back)
        local okS, sErr, partialCommit = saveWithinTx(tbl, username, p)
        if not okS then
            WH_Storage.abortBusinessTx(txKey)
            if type(E.resetCache) == "function" then pcall(E.resetCache) end
            if partialCommit then
                -- P0-03: Accounts committed on disk while Craps failed -> DO NOT restore bets into live play; freeze table!
                hadPartialCommit = true
                tbl.frozen = true
                tbl.frozenReason = "craps_partial_commit:" .. tostring(username)
            else
                p.bets = prevBets
            end
            print("[KnoxGamble] Craps settle save failed for " .. tostring(username) .. ": " .. tostring(sErr))
            return false
        end
        local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
        if not fOk then
            hadPartialCommit = true
            tbl.frozen = true
            tbl.frozenReason = "craps_tx_finish_failed:" .. tostring(username)
            pcall(WH_Storage.setPersistentLock, "casino", "craps", "craps_tx_finish_failed:" .. tostring(username))
            print("[KnoxGamble] Craps settle finishBusinessTx failed for " .. tostring(username) .. ": " .. tostring(fErr))
            return false
        end
        if counted > 0 then table.insert(rewards, { username = username, staked = counted, returned = countedBack }) end
        results[username] = { net = net, back = back, decided = #res }
        pushList[#pushList + 1] = username
        return true
    end
    for _, username in ipairs(tbl.order) do
        if hadPartialCommit then break end
        settleOne(username, tbl.players[username], false)
    end
    if not hadPartialCommit then
        for rname, r in pairs(tbl.riding) do
            if hadPartialCommit then break end
            settleOne(rname, r, true)
        end
    end
    if hadPartialCommit then
        -- P0-03: Freeze table state; do NOT advance phase/dice/history/shooter/rewards on uncertain partial commit!
        tbl.phase, tbl.roll, tbl.dice = prevPhase, prevRoll, prevDice
        tbl.resultsUntil, tbl.deadline = prevResultsUntil, prevDeadline
        tbl.point, tbl.lastSevenOut = prevPoint, prevLastSevenOut
        tbl.lastResults = results
        return
    end
    tbl.phase, tbl.roll, tbl.dice = "results", prevRoll + 1, { d1, d2 }
    tbl.resultsUntil, tbl.deadline = now() + CS.RESULTS_MS, nil
    tbl.lastSevenOut = sevenOut or nil
    table.insert(tbl.history, 1, { d1, d2 })
    if #tbl.history > CS.HISTORY then table.remove(tbl.history) end
    tbl.lastResults = results
    for _, uname in ipairs(pushList) do
        local pl = online(uname)
        if pl then E.push(pl) end
    end
    -- the computer players' pretend chips, after everyone's paid
    safely("bots", function()
        for _, b in ipairs(tbl.bots) do b.bets = CR.settle(b.bets, d1, d2, point) end
    end)
    if sevenOut then nextShooter(tbl) end
    -- now pay: people and riders who are here
    for _, username in ipairs(tbl.order) do CS.payOwed(username) end
    for rname, r in pairs(tbl.riding) do
        CS.payOwed(rname)
        if #r.bets == 0 then tbl.riding[rname], riders[rname] = nil, nil end
    end
    for _, e in ipairs(rewards) do
        local player = online(e.username)
        if player and not player:isDead() then S.rewards(player, e.staked, e.returned, "craps") end
    end
    broadcast(tbl, nil)
end

local function closeTable(tbl, why, gone)
    if tbl.closing or isCrapsLocked(tbl) then return end
    tbl.closing = true
    local allCommitted = true
    -- people: every bet (a table that's gone finishes bets with a number with server rolls)
    for _, username in ipairs(tbl.order) do
        if tbl.frozen then allCommitted = false; break end
        local p = tbl.players[username]
        local bets = p.bets
        local committed = (#bets == 0)
        if #bets > 0 then
            local txKey = "craps:" .. tostring(username)
            local txOk = WH_Storage.beginBusinessTx(txKey, "casino")
            if txOk then
                if gone then
                    finishHeld(username, { point = tbl.point, bets = bets })
                else
                    finishHeld(username, { bets = bets })
                end
                local okA = E.saveDb()
                if okA then
                    local prevH = store().held[username]
                    store().held[username] = nil
                    local okC = persistCraps()
                    if okC then
                        local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
                        if fOk then
                            p.bets = {}
                            committed = true
                        else
                            allCommitted = false
                            tbl.frozen = true
                            tbl.frozenReason = "craps_close_tx_finish_failed:" .. tostring(username)
                            pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
                            print("[KnoxGamble] Craps closeTable finishBusinessTx failed for " .. tostring(username) .. ": " .. tostring(fErr))
                            break
                        end
                    else
                        allCommitted = false
                        tbl.frozen = true
                        tbl.frozenReason = "craps_close_partial_commit:" .. tostring(username)
                        store().held[username] = prevH
                        WH_Storage.abortBusinessTx(txKey)
                        pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
                        if type(E.resetCache) == "function" then pcall(E.resetCache) end
                        break
                    end
                else
                    WH_Storage.abortBusinessTx(txKey)
                    if type(E.resetCache) == "function" then pcall(E.resetCache) end
                end
            else
                print("[KnoxGamble] Craps closeTable skipped locked player " .. tostring(username))
            end
        end
        if committed then
            members[username] = nil
            CS.payOwed(username)
            local player = online(username)
            if player then if #bets > 0 then E.push(player) end; S.reply(player, "crClosed", { message = why }) end
        end
    end
    if not tbl.frozen then
        for rname, r in pairs(tbl.riding) do
            if tbl.frozen then allCommitted = false; break end
            local bets = r.bets
            local committed = (#bets == 0)
            if #bets > 0 then
                local txKey = "craps:" .. tostring(rname)
                local txOk = WH_Storage.beginBusinessTx(txKey, "casino")
                if txOk then
                    finishHeld(rname, { point = tbl.point, bets = bets })
                    local okA = E.saveDb()
                    if okA then
                        local prevH = store().held[rname]
                        store().held[rname] = nil
                        local okC = persistCraps()
                        if okC then
                            local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
                            if fOk then
                                r.bets = {}
                                committed = true
                            else
                                allCommitted = false
                                tbl.frozen = true
                                tbl.frozenReason = "craps_close_rider_tx_finish_failed:" .. tostring(rname)
                                pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
                                print("[KnoxGamble] Craps closeTable finishBusinessTx failed for rider " .. tostring(rname) .. ": " .. tostring(fErr))
                                break
                            end
                        else
                            allCommitted = false
                            tbl.frozen = true
                            tbl.frozenReason = "craps_close_rider_partial_commit:" .. tostring(rname)
                            store().held[rname] = prevH
                            WH_Storage.abortBusinessTx(txKey)
                            pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
                            if type(E.resetCache) == "function" then pcall(E.resetCache) end
                            break
                        end
                    else
                        WH_Storage.abortBusinessTx(txKey)
                        if type(E.resetCache) == "function" then pcall(E.resetCache) end
                    end
                else
                    print("[KnoxGamble] Craps closeTable skipped locked rider " .. tostring(rname))
                end
            end
            if committed then
                riders[rname] = nil
                CS.payOwed(rname)
                local rplayer = online(rname)
                if rplayer and #bets > 0 then E.push(rplayer) end
            else
                allCommitted = false
            end
        end
    else
        allCommitted = false
    end
    for _, username in ipairs(tbl.order) do
        if members[username] ~= nil then allCommitted = false; break end
    end
    if allCommitted then
        tables[tbl.key] = nil
    else
        tbl.frozen = true
        tbl.closing = nil
    end
end

-- Takes a person off the table: bets that can come down come back; Pass/Come bets with a number ride on.
local function leave(tbl, username, why, quiet)
    if isCrapsLocked(tbl) then return false end
    local p = tbl.players[username]
    if not p then return end
    local txKey = "craps:" .. tostring(username)
    local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
    if not txOk then
        print("[KnoxGamble] Craps leave blocked by tx lock for " .. tostring(username) .. ": " .. tostring(txErr))
        return
    end
    local prevBets = copyBets(p.bets)
    local stays, back = {}, 0
    for _, b in ipairs(p.bets) do
        if CR.canTakeDown(b, tbl.point) then finishHeld(username,{bets={b}}); back = back + b.amount + (b.odds or 0)
        else table.insert(stays, b) end
    end
    addOwed(username, back)
    p.bets = stays
    local okS, sErr, partialCommit = saveWithinTx(tbl, username, p)
    if not okS then
        WH_Storage.abortBusinessTx(txKey)
        if type(E.resetCache) == "function" then pcall(E.resetCache) end
        if partialCommit then
            tbl.frozen = true
            tbl.frozenReason = "craps_leave_partial_commit:" .. tostring(username)
        else
            p.bets = prevBets
        end
        print("[KnoxGamble] Craps leave save failed for " .. tostring(username) .. ": " .. tostring(sErr))
        return false
    end
    local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
    if not fOk then
        tbl.frozen = true
        tbl.frozenReason = "craps_leave_tx_finish_failed:" .. tostring(username)
        pcall(WH_Storage.setPersistentLock, "casino", "craps", "craps_leave_tx_finish_failed:" .. tostring(username))
        print("[KnoxGamble] Craps leave finishBusinessTx failed for " .. tostring(username) .. ": " .. tostring(fErr))
        return false
    end
    if #stays > 0 then
        tbl.riding[username] = { name = p.name, colour = p.colour, mode = "cash", bets = stays }
        riders[username] = tbl.key
    end
    tbl.players[username] = nil
    members[username] = nil
    for i, name in ipairs(tbl.order) do if name == username then table.remove(tbl.order, i) break end end
    reseat(tbl)
    CS.payOwed(username)
    local player = online(username)
    if player and back > 0 then E.push(player) end
    if player and not quiet then
        S.reply(player, "crClosed", { message = why or (#stays > 0 and KG.M("IGUI_KnoxGamble_Craps_LeftRiding") or nil) })
    end
    if #tbl.order == 0 and empty(tbl.riding) then
        tables[tbl.key] = nil
    else
        broadcast(tbl, nil)
    end
end
CS.leave = leave
CS.rollForTest = roll
CS.closeTableForTest = closeTable

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

function ACTIONS.open(player, args)
    if isCrapsLocked(nil) then return S.reply(player, "crClosed", { message = "craps_locked" }) end
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    local square = x and y and z and getCell():getGridSquare(x, y, z)
    local t = CR.tableAt(square)
    if not t then return S.reply(player, "crClosed", { message = KG.M("IGUI_KnoxGamble_Craps_NoTable") }) end
    local key = t.x .. "," .. t.y .. "," .. t.z
    local username = S.keyOf(player)
    -- bets on (or riding at) another craps table: that table first (held bets are one table per person)
    local other = riders[username] or members[username]
    if other and other ~= key and tables[other] then
        local o = tables[other]
        local mine = (o.players[username] and o.players[username].bets) or (o.riding[username] and o.riding[username].bets) or {}
        if #mine > 0 then return S.reply(player, "crClosed", { message = KG.M("IGUI_KnoxGamble_Craps_BetsElsewhere") }) end
    end
    if members[username] and members[username] ~= key then
        local old = tables[members[username]]
        if old then leave(old, username, nil, true) else members[username] = nil end
    end
    local tbl = tables[key]
    if not tbl then
        tbl = { key = key, x = t.x, y = t.y, z = t.z, nx = t.nx, ny = t.ny, face = t.face, roll = 0, history = {},
            players = {}, order = {}, riding = {}, bots = {}, seats = {}, shooterIndex = 1 }
        setBots(tbl)
        reseat(tbl)
        startBetting(tbl)
        tables[key] = tbl
    end
    if not inReach(tbl, player) then
        if #tbl.order == 0 and empty(tbl.riding) then tables[key] = nil end
        return S.reply(player, "crClosed", { message = KG.M("IGUI_KnoxGamble_Craps_StandAt") })
    end
    if not tbl.players[username] then
        if #tbl.order >= CS.MAX_PEOPLE then return S.reply(player, "crClosed", { message = KG.M("IGUI_KnoxGamble_Craps_Full") }) end
        local used = {}
        for _, p in pairs(tbl.players) do used[p.colour] = true end
        local colour = 1
        while used[colour] do colour = colour + 1 end
        local p = { name = (player.getDisplayName and player:getDisplayName()) or username, colour = colour, mode = "cash", chips = KG.funStack, bets = {} }
        -- coming back to a table where your bets are still riding: they're yours again
        local r = tbl.riding[username]
        if r then
            p.mode, p.bets, p.colour = "cash", r.bets, r.colour
            tbl.riding[username], riders[username] = nil, nil
        end
        tbl.players[username] = p
        table.insert(tbl.order, username)
        local fresh = #tbl.order == 1 and tbl.roll == 0
        reseat(tbl)
        -- the first person at a new table gets the dice first
        if fresh then for i, s in ipairs(tbl.seats) do if s.username == username then tbl.shooterIndex = i end end end
    end
    members[username] = key
    broadcast(tbl, nil, { [username] = KG.M("IGUI_KnoxGamble_Craps_Welcome") })
end

-- The player's bet matching (kind, n) that hasn't moved, or nil.
local function findBet(p, kind, n)
    for i, b in ipairs(p.bets) do
        if b.kind == kind and b.n == n then return b, i end
    end
    return nil
end

local function refuse(player, tbl, text) S.reply(player, "crState", viewFor(tbl, S.keyOf(player), text)) end

-- Is this command about the roll the client saw? (a click that crossed a roll is refused)
local function current(tbl, args) return tonumber(args.roll) == tbl.roll and tbl.phase == "betting" end

function ACTIONS.bet(player, args, tbl, p)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    if not current(tbl, args) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_DiceMoved")) end
    if not inReach(tbl, player) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_StandAt")) end
    local bet = CR.clean(args.bet)
    if not bet then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NotABet")) end
    if not CR.canBet(bet.kind, bet.n, tbl.point) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NotNow")) end
    if onTable(p.bets) + bet.amount > KG.maxBet then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_Limit", KG.money(KG.maxBet))) end
    local existing = findBet(p, bet.kind, bet.n)
    if not existing and #p.bets >= CS.MAX_BETS then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Roulette_ThatSTooMany")) end
    local username = S.keyOf(player)
    local txKey = "craps:" .. tostring(username)
    local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
    if not txOk then return refuse(player, tbl, "tx_locked:" .. tostring(txErr)) end
    local target = existing or bet
    target.mcKey = target.mcKey or E.uid("crapsflat")
    target.mcOdds = target.mcOdds or E.uid("crapsodds")
    if not E.hold(player, bet.amount, "craps", target.mcKey) then
        WH_Storage.finishBusinessTx(txKey, "casino")
        return refuse(player, tbl, S.noCash(KG.M("IGUI_KnoxGamble_Roulette_YouDonTHave2")))
    end
    if existing then
        existing.amount = existing.amount + bet.amount
    else
        bet.ax, bet.ay = chipSpot(bet, args.ax, args.ay)
        table.insert(p.bets, bet)
    end
    local okS, sErr, partialCommit = saveWithinTx(tbl, username, p)
    if not okS then
        WH_Storage.abortBusinessTx(txKey)
        if partialCommit then
            tbl.frozen = true
            tbl.frozenReason = "craps_bet_partial_commit:" .. tostring(username)
            if type(E.resetCache) == "function" then pcall(E.resetCache) end
        else
            if existing then
                existing.amount = existing.amount - bet.amount
            else
                table.remove(p.bets)
            end
            E.refundPlayer(player, "craps", bet.amount, target.mcKey)
        end
        return refuse(player, tbl, "save_failed:" .. tostring(sErr))
    end
    local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
    if not fOk then
        tbl.frozen = true
        tbl.frozenReason = "craps_bet_tx_finish_failed:" .. tostring(username)
        pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
        return refuse(player, tbl, "tx_finish_failed:" .. tostring(fErr))
    end
    Rooms.ready(tbl,p,false)
    broadcast(tbl, nil)
end

-- Sets the odds behind a bet with a number to `amount` (more or less, or 0 to take them off).
function ACTIONS.odds(player, args, tbl, p)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    if not current(tbl, args) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_DiceMoved")) end
    if not inReach(tbl, player) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_StandAt")) end
    local kind, n = tostring(args.kind or ""), tonumber(args.n)
    local bet
    for _, b in ipairs(p.bets) do
        if b.kind == kind and (b.n == n or ((kind == "pass" or kind == "dontpass") and b.n == nil)) then bet = b end
    end
    local number = bet and CR.numberOf(bet, tbl.point)
    if not bet or not number then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NoNumberYet")) end
    local amount = math.floor(tonumber(args.amount) or -1)
    if amount < 0 or amount ~= amount then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NotABet")) end
    local unit = CR.oddsUnit(bet.kind, number)
    if amount % unit ~= 0 then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_OddsUnit", KG.money(unit))) end
    local limit = CR.oddsLimit(bet.kind, number, bet.amount)
    if amount > limit then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_OddsMax", KG.money(limit))) end
    local change = amount - (bet.odds or 0)
    if onTable(p.bets) + change > KG.maxBet then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_Limit", KG.money(KG.maxBet))) end
    local username = S.keyOf(player)
    local txKey = "craps:" .. tostring(username)
    local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
    if not txOk then return refuse(player, tbl, "tx_locked:" .. tostring(txErr)) end
    local prevOdds = bet.odds
    if change > 0 then
        bet.mcOdds = bet.mcOdds or E.uid("crapsodds")
        if not E.hold(player, change, "craps", bet.mcOdds) then
            WH_Storage.finishBusinessTx(txKey, "casino")
            return refuse(player, tbl, S.noCash(KG.M("IGUI_KnoxGamble_Roulette_YouDonTHave2")))
        end
    end
    bet.odds = amount > 0 and amount or nil
    if change < 0 then E.refundPlayer(player, "craps", -change, bet.mcOdds) end
    local okS, sErr, partialCommit = saveWithinTx(tbl, username, p)
    if not okS then
        WH_Storage.abortBusinessTx(txKey)
        if partialCommit then
            tbl.frozen = true
            tbl.frozenReason = "craps_odds_partial_commit:" .. tostring(username)
            if type(E.resetCache) == "function" then pcall(E.resetCache) end
        else
            bet.odds = prevOdds
            if change > 0 then E.refundPlayer(player, "craps", change, bet.mcOdds) end
        end
        return refuse(player, tbl, "save_failed:" .. tostring(sErr))
    end
    local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
    if not fOk then
        tbl.frozen = true
        tbl.frozenReason = "craps_odds_tx_finish_failed:" .. tostring(username)
        pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
        return refuse(player, tbl, "tx_finish_failed:" .. tostring(fErr))
    end
    if change ~= 0 then Rooms.ready(tbl, p, false) end
    if change < 0 then CS.payOwed(username) end
    broadcast(tbl, nil)
end

function ACTIONS.takedown(player, args, tbl, p)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    if not current(tbl, args) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_DiceMoved")) end
    local kind, n = tostring(args.kind or ""), tonumber(args.n)
    local bet, index = findBet(p, kind, n)
    if not bet then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NotABet")) end
    if not CR.canTakeDown(bet, tbl.point) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_Contract")) end
    local username = S.keyOf(player)
    local txKey = "craps:" .. tostring(username)
    local txOk, txErr = WH_Storage.beginBusinessTx(txKey, "casino")
    if not txOk then return refuse(player, tbl, "tx_locked:" .. tostring(txErr)) end
    table.remove(p.bets, index)
    E.refundPlayer(player, "craps", nil, bet.mcKey)
    E.refundPlayer(player, "craps", nil, bet.mcOdds)
    local okS, sErr, partialCommit = saveWithinTx(tbl, username, p)
    if not okS then
        WH_Storage.abortBusinessTx(txKey)
        if partialCommit then
            tbl.frozen = true
            tbl.frozenReason = "craps_takedown_partial_commit:" .. tostring(username)
            if type(E.resetCache) == "function" then pcall(E.resetCache) end
        else
            table.insert(p.bets, index, bet)
        end
        return refuse(player, tbl, "save_failed:" .. tostring(sErr))
    end
    local fOk, fErr = WH_Storage.finishBusinessTx(txKey, "casino")
    if not fOk then
        tbl.frozen = true
        tbl.frozenReason = "craps_takedown_tx_finish_failed:" .. tostring(username)
        pcall(WH_Storage.setPersistentLock, "casino", "craps", tbl.frozenReason)
        return refuse(player, tbl, "tx_finish_failed:" .. tostring(fErr))
    end
    Rooms.ready(tbl, p, false)
    CS.payOwed(username)
    broadcast(tbl, nil)
end

function ACTIONS.roll(player, args, tbl, p)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    if not current(tbl, args) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_DiceMoved")) end
    local s = shooter(tbl)
    if not s or s.username ~= S.keyOf(player) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_NotYourDice")) end
    if not inReach(tbl, player) then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Craps_StandAt")) end
    if tbl.pausedBy then return refuse(player, tbl, KG.M("IGUI_KnoxGamble_Roulette_PausedWaitingFor", tbl.pausedBy)) end
    -- The shooter's click confirms only their own readiness, never the room's.
    Rooms.ready(tbl,p,true)
    if not Rooms.allReady(tbl,1) then return broadcast(tbl,KnoxGamble.M("IGUI_WinterHome0844_57dc6679a751")) end
    roll(tbl)
end

function ACTIONS.ready(player, args, tbl, p)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    if not current(tbl, args) then return end
    Rooms.ready(tbl,p,not p.ready)
    if Rooms.allReady(tbl,1) and not tbl.pausedBy then return roll(tbl) end
    broadcast(tbl, nil)
end





-- The window asking how things stand (it thinks the table is stuck between rolls).
function ACTIONS.view(player, args, tbl)
    if isDebugEnabled and isDebugEnabled() then
        print("[KnoxGamble] Craps " .. tbl.key .. ": view asked; phase " .. tostring(tbl.phase) .. ", roll " .. tbl.roll
            .. ", results until " .. tostring(tbl.resultsUntil) .. ", now " .. tostring(now()))
    end
    refuse(player, tbl, nil)
end

function ACTIONS.pause(player, args, tbl, p)
    p.paused = true
    p.pauseSince=p.pauseSince or now()
    CS.updatePause(tbl)
    broadcast(tbl, nil)
end

function ACTIONS.resume(player, args, tbl, p)
    p.paused = nil
    p.pauseSince=nil
    CS.updatePause(tbl)
    broadcast(tbl, nil)
end

function ACTIONS.leave(player, args, tbl)
    local locked, lockReason = isCrapsLocked(tbl)
    if locked then return refuse(player, tbl, "craps_locked:" .. tostring(lockReason)) end
    leave(tbl, S.keyOf(player))
end

-- Only people with bets down can hold the table up (danger or stepped away), and only with others there.
function CS.updatePause(tbl)
    local names = {}
    for _, username in ipairs(tbl.order) do
        local p = tbl.players[username]
        if (p.paused or p.awaySince) and #p.bets > 0 then table.insert(names, p.name) end
    end
    tbl.pausedBy = #names > 0 and table.concat(names, ", ") or nil
end

---------------------------------------------------------------------------
-- Every few ticks
---------------------------------------------------------------------------

local function everyoneReady(tbl)
    return Rooms.allDecided(tbl,function(p)return p.ready end)
end

function CS.tickTable(tbl, t)
    if isCrapsLocked(tbl) then return end
    -- the table itself is gone (only a loaded square counts: an unloaded one isn't "gone")
    local square = getCell():getGridSquare(tbl.x, tbl.y, tbl.z)
    if square and not CR.tableAt(square) then return closeTable(tbl, KG.M("IGUI_KnoxGamble_Craps_Gone"), true) end
    if #tbl.order == 0 and empty(tbl.riding) then tables[tbl.key] = nil return end      -- nobody and nothing left
    for i = #tbl.order, 1, -1 do
        local username = tbl.order[i]
        local p = tbl.players[username]
        local player = online(username)
        if not player or player:isDead() then
            leave(tbl, username)
        elseif p then
            if inReach(tbl, player) then p.awaySince = nil
            else
                p.awaySince = p.awaySince or t
                if t - p.awaySince > CS.AWAY_MS then leave(tbl, username, KG.M("IGUI_KnoxGamble_Craps_WalkedAway")) end
            end
        end
    end
    if not tables[tbl.key] then return end
    for _,username in ipairs({unpack(tbl.order)}) do
        local p=tbl.players[username]
        if p and p.pauseSince and t-p.pauseSince>=CS.PAUSE_MS then
            leave(tbl,username,KG.M("IGUI_KnoxGamble_Craps_WalkedAway"))
        end
    end
    if not tables[tbl.key] then return end
    CS.updatePause(tbl)
    if tbl.phase == "results" then
        if t >= tbl.resultsUntil then startBetting(tbl) broadcast(tbl, nil) end
        return
    end
    if tbl.pausedBy and timed(tbl) then
        if tbl.deadline then tbl.deadline = tbl.deadline + 250 end
        return
    end
    local s = shooter(tbl)
    -- The existing roll deadline also bounds a client that never confirms.
    -- Release that client's cancellable bets; established line bets ride on.
    if timed(tbl) and tbl.deadline and t>=tbl.deadline and not everyoneReady(tbl) then
        for _,username in ipairs({unpack(tbl.order)}) do
            local p=tbl.players[username]
            if p and not p.ready then leave(tbl,username,KG.M("IGUI_KnoxGamble_Craps_WalkedAway")) end
        end
        if tables[tbl.key] and #tbl.order>0 and everyoneReady(tbl) then roll(tbl) end
        return
    end
    if #tbl.order == 0 then
        -- nobody here but bets still riding: the table rolls on by itself
        if not tbl.botAt then tbl.botAt = t + CS.RIDER_MS end
        if t >= tbl.botAt then roll(tbl) end
        return
    end
    if s and s.bot then
        local due = everyoneReady(tbl)
        if due then
            tbl.botAt = tbl.botAt or (t + CS.COMPUTER_MS)
            if t >= tbl.botAt then roll(tbl) end
        end
    elseif s and everyoneReady(tbl) and timed(tbl) and t >= tbl.deadline then
        roll(tbl)                                   -- out of time: the dice are thrown for you
    end
end

local lastTick = nil
function CS.tick()
    local t = now()
    if lastTick and t - lastTick < 250 then return end
    lastTick = t
    for _, tbl in pairs(tables) do
        local ok, err = pcall(CS.tickTable, tbl, t)
        if not ok then print("[KnoxGamble] Craps table error: " .. tostring(err)) end
    end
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
        rt.wakeTask("kg_craps", 250, _whTickFn)
    end
end
function CS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    local username = S.keyOf(player)
    if name == "open" then
        local other = S.inAnyGame(player)
        if other and other ~= "craps" then return S.reply(player, "crClosed", { message = S.alreadyPlaying(other) }) end
        if not members[username] then
            S.refundLeftover(player)
            CS.refund(player)
        end
        return ACTIONS.open(player, args)
    end
    local key = members[username]
    local tbl = key and tables[key]
    if not tbl then return S.reply(player, "crClosed", {}) end
    local action = ACTIONS[name]
    if not action then return end
    return action(player, args, tbl, tbl.players[username])
end

_whTickFn = function()
    local ok, err = pcall(CS.tick)
    if not ok then print("[KnoxGamble] Craps error: " .. tostring(err)) end
    if not _whHasAny(tables) then lastTick = nil; return false end
end
