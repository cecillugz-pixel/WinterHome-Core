-- Automated & regression test suite for WinterHome Appearance Design Center.
-- Enforces Project Zomboid B42.22.2 Kahlua constraints:
--   * Global `next` is nil (Kahlua does not expose next)
--   * `os.date` is nil (Kahlua does not expose os.date)
-- Tests BOTH isolated unit logic AND the REAL Server.lua + Applier.lua end-to-end.
-- Run with: lua5.1 tests/modules/appearance/test_appearance.lua

next = nil
if os then os.date = nil end

-- Resolve module paths from repo root
package.path = "src/modules/appearance/shared/?.lua;src/modules/appearance/server/?.lua;" .. package.path
local _orig_require = require
local mockedModules = {}
function require(name)
    if mockedModules[name] then return mockedModules[name] end
    local mapped = name:gsub("^WinterHomeAppearance/", "")
    return _orig_require(mapped)
end

-- Minimal B42.22.2 Java-like mocks matching verified bytecode signatures
ImmutableColor = {}
function ImmutableColor.new(r, g, b, a)
    return {
        _r = r, _g = g, _b = b, _a = a or 1,
        getRedFloat = function(self) return self._r end,
        getGreenFloat = function(self) return self._g end,
        getBlueFloat = function(self) return self._b end,
    }
end

local function jlist(arr)
    return {
        size = function() return #arr end,
        get = function(_, idx) return arr[idx + 1] end,
    }
end

local hairStylesDB = {
    male = {
        Short = { isAttached = false },
        Long = { isAttached = false },
        Ponytail = { isAttached = true },
        ModSpiky = { isAttached = false },
        Bald = { isAttached = false },
    },
    female = {
        Long = { isAttached = false },
        Bob = { isAttached = false },
        Bun = { isAttached = true },
        ModWave = { isAttached = false },
    },
}

function getAllHairStyles(female)
    if female then
        return jlist({ "Long", "Bob", "Bun", "ModWave" })
    end
    return jlist({ "Short", "Long", "Ponytail", "ModSpiky", "Bald" })
end

function getHairStylesInstance()
    return {
        FindMaleStyle = function(_, name)
            local s = hairStylesDB.male[name]
            if not s then return nil end
            return { getName = function() return name end, isAttachedHair = function() return s.isAttached end }
        end,
        FindFemaleStyle = function(_, name)
            local s = hairStylesDB.female[name]
            if not s then return nil end
            return { getName = function() return name end, isAttachedHair = function() return s.isAttached end }
        end,
    }
end

function getAllBeardStyles()
    return jlist({ "", "Full", "Goatee", "ModViking" })
end

function getAllVoiceStyles()
    local styles = {
        { name = "Male 1", prefix = "VoiceMale", type = 0, body = 0 },
        { name = "Male 2", prefix = "VoiceMale", type = 1, body = 0 },
        { name = "Male 3", prefix = "VoiceMale", type = 2, body = 0 },
        { name = "Female 1", prefix = "VoiceFemale", type = 0, body = 1 },
        { name = "Female 2", prefix = "VoiceFemale", type = 1, body = 1 },
    }
    local objs = {}
    for _, s in ipairs(styles) do
        objs[#objs + 1] = {
            getName = function() return s.name end,
            getPrefix = function() return s.prefix end,
            getVoiceType = function() return s.type end,
            getBodyTypeDefault = function() return s.body end,
        }
    end
    return jlist(objs)
end

local COMMON_COLORS = {
    ImmutableColor.new(0.2, 0.15, 0.1, 1),
    ImmutableColor.new(0.8, 0.7, 0.3, 1),
    ImmutableColor.new(0.6, 0.2, 0.15, 1),
    ImmutableColor.new(0.1, 0.1, 0.1, 1),
}

local syncVisualCalls = 0
local serverMode = true
local nowMs = 10000
local uuidSeq = 0
function isServer() return serverMode end
function isClient() return false end
function sendHumanVisual(p) syncVisualCalls = syncVisualCalls + 1 end
function getTimestampMs() return nowMs end
function getTimestamp() return math.floor(nowMs / 1000) end
function getRandomUUID() uuidSeq = uuidSeq + 1; return "uuid-" .. uuidSeq end

local sentCommands = {}
function sendServerCommand(player, module, cmd, args)
    sentCommands[#sentCommands + 1] = { player = player, module = module, cmd = cmd, args = args }
end

local onlinePlayersList = {}
function getOnlinePlayers()
    return jlist(onlinePlayersList)
end

local modDataStore = {}
ModData = {
    getOrCreate = function(key)
        modDataStore[key] = modDataStore[key] or {}
        return modDataStore[key]
    end,
}

Events = {
    OnServerStarted = { Add = function(fn) Events._onServerStarted = fn end },
    OnGameStart = { Add = function(fn) Events._onGameStart = fn end },
    OnClientCommand = { Add = function(fn) Events._onClientCommand = fn end },
}

local function makeMockPlayer(opts)
    opts = opts or {}
    local female = opts.female == true
    local bodyVisuals = {}
    if opts.hairStubble then
        bodyVisuals[female and "Base.F_Hair_Stubble" or "Base.M_Hair_Stubble"] = true
    end
    if opts.beardStubble and not female then
        bodyVisuals["Base.M_Beard_Stubble"] = true
    end
    if opts.tattoo then
        bodyVisuals["Base.Custom_Tattoo"] = true
    end

    local hv = {
        _female = female,
        _hairModel = opts.hairModel or (female and "Long" or "Short"),
        _nonAttachedHair = opts.nonAttachedHair,
        _hairColor = opts.hairColor or COMMON_COLORS[1],
        _naturalHairColor = opts.naturalHairColor or COMMON_COLORS[1],
        _beardModel = female and "" or (opts.beardModel or ""),
        _beardColor = opts.beardColor or COMMON_COLORS[1],
        _naturalBeardColor = opts.naturalBeardColor or COMMON_COLORS[1],
        _skinIndex = opts.skinIndex or 1,
        _skinTextureName = opts.skinTextureName,
        _bodyHair = female and -1 or (opts.bodyHair or -1),
        _bodyVisuals = bodyVisuals,
        _failStubbleAdd = opts.failStubbleAdd == true,
    }
    function hv:getHairModel() return self._hairModel end
    function hv:setHairModel(v) self._hairModel = v end
    function hv:getNonAttachedHair() return self._nonAttachedHair end
    function hv:setNonAttachedHair(v) self._nonAttachedHair = v end
    function hv:getHairColor() return self._hairColor end
    function hv:setHairColor(v) self._hairColor = v end
    function hv:getNaturalHairColor() return self._naturalHairColor end
    function hv:setNaturalHairColor(v) self._naturalHairColor = v end
    function hv:getBeardModel() return self._beardModel end
    function hv:setBeardModel(v) self._beardModel = v end
    function hv:getBeardColor() return self._beardColor end
    function hv:setBeardColor(v) self._beardColor = v end
    function hv:getNaturalBeardColor() return self._naturalBeardColor end
    function hv:setNaturalBeardColor(v) self._naturalBeardColor = v end
    function hv:getSkinTextureIndex() return self._skinIndex end
    function hv:setSkinTextureIndex(v) self._skinIndex = v end
    function hv:setSkinTextureName(v) self._skinTextureName = v end
    function hv:getSkinTexture()
        if self._skinTextureName ~= nil then return self._skinTextureName end
        local base = (self._female and "FemaleBody0" or "MaleBody0") .. tostring(self._skinIndex + 1)
        if not self._female and self._bodyHair >= 0 then
            return base .. "a"
        end
        return base
    end
    function hv:getBodyHairIndex() return self._bodyHair end
    function hv:setBodyHairIndex(v) self._bodyHair = v end
    function hv:hasBodyVisualFromItemType(id) return self._bodyVisuals[id] == true end
    function hv:addBodyVisualFromItemType(id)
        if self._failStubbleAdd then return nil end
        self._bodyVisuals[id] = true
        return { itemType = id }
    end
    function hv:removeBodyVisualFromItemType(id) self._bodyVisuals[id] = nil end

    local desc = {
        _prefix = opts.voicePrefix or (female and "VoiceFemale" or "VoiceMale"),
        _type = opts.voiceType or 0,
        _pitch = opts.voicePitch or 0.0,
        _forename = "Alice",
        _surname = "Winter",
        _profession = "fireofficer",
    }
    function desc:getCommonHairColor() return jlist(COMMON_COLORS) end
    function desc:getVoicePrefix() return self._prefix end
    function desc:setVoicePrefix(v) self._prefix = v end
    function desc:getVoiceType() return self._type end
    function desc:setVoiceType(v) self._type = v end
    function desc:getVoicePitch() return self._pitch end
    function desc:setVoicePitch(v) self._pitch = v end
    function desc:getHumanVisual() return hv end

    local p = {
        _username = opts.username or "Player1",
        _onlineID = opts.onlineID or 42,
        _female = female,
        _dead = false,
        _admin = opts.admin == true,
        _hv = hv,
        _desc = desc,
        _hairGrowResets = 0,
        _beardGrowResets = 0,
        _modelResets = 0,
        _inventory = { "Base.Axe", "Base.Bag_BigHikingBag" },
        _traits = { "Brave", "Stout" },
        _modData = { WinterHomeTitle = "BlackGold" },
    }
    function p:getUsername() return self._username end
    function p:getOnlineID() return self._onlineID end
    function p:isFemale() return self._female end
    function p:isDead() return self._dead end
    function p:getHumanVisual() return self._hv end
    function p:getDescriptor() return self._desc end
    function p:setVoiceType(v) self._desc:setVoiceType(v) end
    function p:setVoicePitch(v) self._desc:setVoicePitch(v) end
    function p:resetHairGrowingTime() self._hairGrowResets = self._hairGrowResets + 1 end
    function p:resetBeardGrowingTime() self._beardGrowResets = self._beardGrowResets + 1 end
    function p:resetModel() self._modelResets = self._modelResets + 1 end
    return p
end

local M = require "WinterHomeAppearance/Appearance"
local L = require "WinterHomeAppearance/Localization"
local Config = require "WinterHomeAppearance/Config"
local Applier = require "WinterHomeAppearance/Applier"

-- Wire realistic MewrenBandit/API and YeseMarketServer mocks so we can run REAL Server.lua!
local npcServices = {}
local npcAuthEnabled = true
mockedModules["MewrenBandit/API"] = {
    Admin = function(p) return p and p._admin == true end,
    RegisterService = function(key, spec) npcServices[key] = spec end,
    Server = {
        Authorize = function(player, npcID, actionID, ticket)
            if not npcAuthEnabled or ticket ~= "valid-ticket" then return nil end
            return { npc = { id = npcID }, action = { id = actionID, service = M.SERVICE } }
        end,
    },
}

local wallets = {}
local flowLogs = {}
local stateSyncCount = 0
local throwAfterPayDeduct = false
local throwInFlow = false

YeseMarketServer = {
    ClampCoins = function(v) return math.max(0, math.floor(tonumber(v) or 0)) end,
    PlayerData = function(p)
        local u = p:getUsername()
        wallets[u] = wallets[u] or { coins = 0, mewCoins = 999 }
        return wallets[u]
    end,
    AddCoins = function(p, amount)
        local d = YeseMarketServer.PlayerData(p)
        d.coins = YeseMarketServer.ClampCoins(d.coins + amount)
        return d.coins
    end,
    Pay = function(p, price)
        local d = YeseMarketServer.PlayerData(p)
        if d.coins < price then return false end
        d.coins = d.coins - price
        if throwAfterPayDeduct then
            error("simulated_transmit_failure_after_deduct")
        end
        return true
    end,
    RecordPlayerFlow = function(p, dir, kind, item, amount, coins, extra)
        if throwInFlow then error("simulated_flow_log_error") end
        flowLogs[#flowLogs + 1] = { user = p:getUsername(), dir = dir, kind = kind, amount = amount, coins = coins }
    end,
    SendPlayerState = function(p)
        stateSyncCount = stateSyncCount + 1
    end,
}

-- Load REAL Server.lua and register NPC service
local Server = require "WinterHomeAppearance/Server"
Server.Register()

local passed, failed = 0, 0
local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        print("[PASS] " .. name)
    else
        failed = failed + 1
        print("[FAIL] " .. name .. (detail and (" :: " .. tostring(detail)) or ""))
    end
end

-- 1. Localization CN/EN parity
do
    local missingEN = 0
    for k in pairs(L.CN) do
        if type(L.EN[k]) ~= "string" or L.EN[k] == "" then missingEN = missingEN + 1 end
    end
    check("1. Localization CN/EN key parity", missingEN == 0 and L.text("IGUI_WHAppearance_ServiceLabel") == "形象设计中心")
end

-- 2-3. Dynamic catalog
do
    local mp = makeMockPlayer({ female = false })
    local fp = makeMockPlayer({ female = true })
    local mCat = M.catalog(false, mp:getDescriptor())
    local fCat = M.catalog(true, fp:getDescriptor())
    check("2. Male catalog loads third-party ModSpiky & ModViking",
        #mCat.hairModel == 5 and #mCat.beardModel == 4 and #mCat.skinIndex == 5 and #mCat.voiceStyle == 3)
    check("3. Female catalog excludes beards & filters female voices",
        #fCat.hairModel == 4 and #fCat.beardModel == 0 and #fCat.voiceStyle == 2)
end

-- 4. Diff-only pricing & independent hairColor vs beardColor
do
    local p = makeMockPlayer({ female = false, hairModel = "Short", beardModel = "Full" })
    local base = M.read(p)
    local cat = M.catalog(false, p:getDescriptor())
    local prices = Config.GetPrices()

    local target = M.copy(base)
    target.hairModel = "ModSpiky"
    target.hairModel = "Short" -- reverted back!
    target.hairColor = M.rgb(COMMON_COLORS[2])

    local q, err = M.quote(base, M.delta(base, target), cat, prices)
    check("4. Diff-only pricing charges only hairColor (not reverted hairModel or beardColor)",
        q ~= nil and err == nil and q.total == prices.hairColor and q.changes.hairColor == prices.hairColor
        and q.changes.hairModel == nil and q.changes.beardColor == nil)
end

-- 5-7. Female restrictions, no_beard, invalid fields
do
    local fp = makeMockPlayer({ female = true })
    local baseF = M.read(fp)
    local catF = M.catalog(true, fp:getDescriptor())
    local prices = Config.GetPrices()
    local q1, e1 = M.quote(baseF, { beardModel = "Full" }, catF, prices)
    local q2, e2 = M.quote(baseF, { bodyHair = 0 }, catF, prices)
    local q3, e3 = M.quote(baseF, { beardStubble = true }, catF, prices)
    local q4, e4 = M.quote(baseF, { hairStubble = true, skinIndex = 3 }, catF, prices)
    check("5. Female rejects beard/bodyHair/beardStubble and allows hairStubble + skinIndex",
        q1 == nil and e1 == "unavailable" and q2 == nil and e2 == "unavailable"
        and q3 == nil and e3 == "unavailable" and q4 ~= nil and e4 == nil
        and q4.total == prices.hairStubble + prices.skinIndex)

    local mp = makeMockPlayer({ female = false, beardModel = "" })
    local _, eNoBeard = M.quote(M.read(mp), { beardColor = M.rgb(COMMON_COLORS[2]) }, M.catalog(false, mp:getDescriptor()), prices)
    check("6. Rejects beardColor change when beardModel is empty", eNoBeard == "no_beard")

    local baseM = M.read(mp)
    local catM = M.catalog(false, mp:getDescriptor())
    local _, r1 = M.quote(baseM, { female = true }, catM, prices)
    local _, r2 = M.quote(baseM, { hairColor = { r = 0.123, g = 0.456, b = 0.789 } }, catM, prices)
    local _, r3 = M.quote(baseM, { skinIndex = 9 }, catM, prices)
    local _, r4 = M.quote(baseM, { hairModel = "NotInstalledModHair" }, catM, prices)
    local _, r5 = M.quote(baseM, { voicePitch = 5.0 }, catM, prices)
    check("7. Rejects gender/arbitrary color/invalid skin/uninstalled hair/out-of-range pitch",
        r1 == "invalid_field" and r2 == "unavailable" and r3 == "invalid_skin"
        and r4 == "unavailable" and r5 == "invalid_pitch")
end

-- 8. BodyHair preview bug regression (vanilla "MaleBody02" must NOT block chest hair "MaleBody02a")
do
    local p = makeMockPlayer({ female = false, skinIndex = 1, bodyHair = -1 })
    local base = M.read(p)
    -- Simulate MCP_ProfileData setting computed vanilla name "MaleBody02" on preview desc
    local previewP = makeMockPlayer({ female = false, skinIndex = 1, bodyHair = -1, skinTextureName = "MaleBody02" })
    local rawSkin = previewP:getHumanVisual():getSkinTexture()
    local customSkin = (not M.isStandardSkinTexture(rawSkin)) and rawSkin or nil
    local target = M.copy(base)
    target.bodyHair = 0
    M.preview(previewP:getDescriptor(), target, base, customSkin)
    check("8. BodyHair preview clears computed vanilla skinTextureName so MaleBody02a renders live",
        customSkin == nil and previewP._hv._skinTextureName == nil and previewP._hv:getSkinTexture() == "MaleBody02a")
end

-- 9-11. Applier + finalize: nonAttachedHair, growth timer deferral, independent colors, custom skin & tattoo preservation
do
    syncVisualCalls = 0
    local p = makeMockPlayer({
        female = false,
        hairModel = "Long",
        beardModel = "Full",
        skinTextureName = "ModCustomSkin_01",
        tattoo = true,
    })
    local base = M.read(p)
    local cat = M.catalog(false, p:getDescriptor())
    local q = M.quote(base, {
        hairModel = "Ponytail",
        hairColor = M.rgb(COMMON_COLORS[2]),
        beardModel = "ModViking",
        hairStubble = true,
        beardStubble = true,
        voiceStyle = { prefix = "VoiceMale", type = 2 },
        voicePitch = 0.35,
    }, cat, Config.GetPrices())

    local res = Applier.apply(p, q.target, q.changes)
    check("9. Applier.apply mutates & verifies without touching growth timers or broadcasting prematurely",
        p._hv._hairModel == "Ponytail" and p._hv._nonAttachedHair == "Long"
        and p._hairGrowResets == 0 and p._beardGrowResets == 0 and syncVisualCalls == 0)

    Applier.finalize(p, res)
    check("10. Applier.finalize resets growth timers, resets model, and broadcasts HumanVisual; custom skin & tattoo intact",
        p._hairGrowResets == 1 and p._beardGrowResets == 1 and p._modelResets == 1 and syncVisualCalls == 1
        and M.same(M.rgb(p._hv._hairColor), M.rgb(COMMON_COLORS[2]))
        and M.same(M.rgb(p._hv._beardColor), M.rgb(COMMON_COLORS[1]))
        and p._hv._skinTextureName == "ModCustomSkin_01"
        and p._hv._bodyVisuals["Base.Custom_Tattoo"] == true
        and p._desc._forename == "Alice" and #p._inventory == 2 and p._modData.WinterHomeTitle == "BlackGold")

    local q2 = M.quote(M.read(p), { hairModel = "Short", skinIndex = 4 }, cat, Config.GetPrices())
    local res2 = Applier.apply(p, q2.target, q2.changes)
    Applier.finalize(p, res2)
    check("11. Untying hair clears nonAttachedHair; explicit skinIndex change clears custom skinTextureName",
        p._hv._hairModel == "Short" and p._hv._nonAttachedHair == nil
        and p._hv._skinIndex == 4 and p._hv._skinTextureName == nil)
end

-- 12-22. END-TO-END REAL Server.lua tests (NPC open, forged ticket, mid-apply partial failure rollback,
--        payment-throws-after-deduct rollback+refund, real confirm + ledger + voice sync, idempotency,
--        post-commit non-fatal error isolation, insufficient coins, dead/expired, admin pricing)
do
    local p = makeMockPlayer({
        username = "Hero",
        onlineID = 7,
        female = false,
        hairModel = "Short",
        beardModel = "Full",
        skinIndex = 1,
        skinTextureName = "ModCustomSkin_99",
    })
    local bystander = makeMockPlayer({ username = "Bystander", onlineID = 8 })
    onlinePlayersList = { p, bystander }
    wallets["Hero"] = { coins = 600, mewCoins = 888 }

    local svc = npcServices[M.SERVICE]
    check("12. Server.lua registered NPC service appearance.design", svc ~= nil and type(svc.onOpen) == "function")

    local openRes = svc.onOpen(p, { id = "npc_barber" }, { id = M.ACTION })
    local sid = openRes.data.session
    check("13. NPC onOpen returns session, base appearance, prices, and Winter Coin balance",
        type(sid) == "string" and openRes.data.balance == 600 and openRes.data.prices.hairModel == 100)

    local function callServer(cmd, args)
        sentCommands = {}
        Server.Receive(M.MODULE, cmd, p, args)
        return sentCommands
    end

    -- Forged ticket
    local cmds = callServer("confirm", {
        session = sid, npcID = "npc_barber", actionID = M.ACTION, ticket = "forged", request = 1,
        delta = { hairModel = "ModSpiky" }, expectedTotal = 100, confirmId = "c0",
    })
    check("14. REAL Server.lua rejects forged NPC ticket",
        #cmds == 1 and cmds[1].args.ok == false and cmds[1].args.error == "unauthorized" and wallets["Hero"].coins == 600)

    -- Mid-apply partial failure: hairModel & skinIndex ARE mutated first, THEN hairStubble fails silently -> must rollback EVERYTHING including ModCustomSkin_99 & 0 coins charged!
    p._hv._failStubbleAdd = true
    syncVisualCalls = 0
    cmds = callServer("confirm", {
        session = sid, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 2,
        delta = { hairModel = "ModSpiky", skinIndex = 4, hairStubble = true }, expectedTotal = 340, confirmId = "c_midfail",
    })
    p._hv._failStubbleAdd = false
    check("15. REAL Server.lua mid-apply partial failure rolls back hairModel, skinIndex, AND customSkinTextureName with 0 coins charged & 0 growth timer resets",
        #cmds == 1 and cmds[1].args.ok == false and cmds[1].args.error == "apply_failed"
        and p._hv._hairModel == "Short" and p._hv._skinIndex == 1
        and p._hv._skinTextureName == "ModCustomSkin_99"
        and p._hairGrowResets == 0 and syncVisualCalls == 0
        and wallets["Hero"].coins == 600 and wallets["Hero"].mewCoins == 888)

    -- Payment throws AFTER deducting data.coins (e.g. Transmit throws) -> appearance rolled back AND exact coins refunded!
    throwAfterPayDeduct = true
    cmds = callServer("confirm", {
        session = sid, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 3,
        delta = { hairModel = "ModSpiky", skinIndex = 3 }, expectedTotal = 300, confirmId = "c_paythrow",
    })
    throwAfterPayDeduct = false
    check("16. REAL Server.lua payment exception after coin deduction rolls back appearance AND refunds exact coins",
        #cmds == 1 and cmds[1].args.ok == false and cmds[1].args.error == "economy_unavailable"
        and p._hv._hairModel == "Short" and p._hv._skinIndex == 1 and p._hv._skinTextureName == "ModCustomSkin_99"
        and wallets["Hero"].coins == 600)

    -- Real successful confirm with hair + voice (including post-commit flow log error isolation!)
    flowLogs = {}
    stateSyncCount = 0
    syncVisualCalls = 0
    throwInFlow = true
    cmds = callServer("confirm", {
        session = sid, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 4,
        delta = { hairModel = "ModSpiky", hairColor = M.rgb(COMMON_COLORS[2]), voiceStyle = { prefix = "VoiceMale", type = 2 }, voicePitch = -0.25 },
        expectedTotal = 400, confirmId = "c_ok",
    })
    throwInFlow = false
    local voiceBroadcasts, resultCmd = 0, nil
    for _, c in ipairs(cmds) do
        if c.cmd == "syncVoice" then voiceBroadcasts = voiceBroadcasts + 1 end
        if c.cmd == "result" then resultCmd = c end
    end
    check("17. REAL Server.lua confirm succeeds even if non-fatal RecordPlayerFlow throws; deducts 400 Winter Coins, leaves mewCoins=888, syncs HumanVisual & broadcasts syncVoice to all 2 online players",
        resultCmd ~= nil and resultCmd.args.ok == true and resultCmd.args.data.paid == 400
        and wallets["Hero"].coins == 200 and wallets["Hero"].mewCoins == 888
        and p._hv._hairModel == "ModSpiky" and p._hairGrowResets == 1
        and syncVisualCalls == 1 and stateSyncCount == 1 and voiceBroadcasts == 2)

    -- Duplicate confirmId is idempotent (no double charge!)
    cmds = callServer("confirm", {
        session = sid, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 5,
        delta = { hairModel = "ModSpiky", hairColor = M.rgb(COMMON_COLORS[2]), voiceStyle = { prefix = "VoiceMale", type = 2 }, voicePitch = -0.25 },
        expectedTotal = 400, confirmId = "c_ok",
    })
    check("18. REAL Server.lua duplicate confirmId is idempotent (zero double charge)",
        #cmds == 1 and cmds[1].args.ok == true and cmds[1].args.data.paid == 400 and wallets["Hero"].coins == 200)

    -- Second session: insufficient Winter Coins (200 < 260)
    local open2 = svc.onOpen(p, { id = "npc_barber" }, { id = M.ACTION })
    local sid2 = open2.data.session
    cmds = callServer("confirm", {
        session = sid2, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 6,
        delta = { skinIndex = 4, beardModel = "Goatee" }, expectedTotal = 260, confirmId = "c_ins",
    })
    check("19. REAL Server.lua rejects insufficient Winter Coins without mutating appearance",
        #cmds == 1 and cmds[1].args.ok == false and cmds[1].args.error == "insufficient"
        and wallets["Hero"].coins == 200 and p._hv._skinIndex == 1)

    -- Non-admin rejected for setPrices; admin succeeds
    cmds = callServer("setPrices", { prices = { hairModel = 250 }, request = 7 })
    check("20. Non-admin rejected for setPrices", #cmds == 1 and cmds[1].args.ok == false and cmds[1].args.error == "admin_required")

    p._admin = true
    cmds = callServer("setPrices", { prices = { hairModel = 250, skinIndex = 500 }, request = 8 })
    check("21. Admin setPrices persists overrides and returns updated prices",
        #cmds == 1 and cmds[1].args.ok == true and cmds[1].args.prices.hairModel == 250 and cmds[1].args.prices.skinIndex == 500)

    cmds = callServer("resetPrices", { request = 9 })
    check("22. Admin resetPrices restores default prices",
        #cmds == 1 and cmds[1].args.ok == true and cmds[1].args.prices.hairModel == 100 and cmds[1].args.prices.skinIndex == 200)

    -- Dead & expired checks
    p._dead = true
    cmds = callServer("confirm", {
        session = sid2, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 10,
        delta = { beardModel = "Goatee" }, expectedTotal = 60, confirmId = "c_dead",
    })
    p._dead = false
    nowMs = nowMs + 200000
    local cmdsExp = callServer("confirm", {
        session = sid2, npcID = "npc_barber", actionID = M.ACTION, ticket = "valid-ticket", request = 11,
        delta = { beardModel = "Goatee" }, expectedTotal = 60, confirmId = "c_exp",
    })
    check("23. REAL Server.lua rejects dead player and expired session",
        cmds[1].args.error == "player_dead" and cmdsExp[1].args.error == "expired")
end

-- 24. BodyHair-only change preserves third-party custom skinTextureName (never wipes custom skin)
do
    local cp = makeMockPlayer({ female = false, skinIndex = 2, bodyHair = -1, skinTextureName = "ModCustomSkin_77" })
    local base = M.read(cp)
    local q = M.quote(base, { bodyHair = 0 }, M.catalog(false, cp:getDescriptor()), Config.GetPrices())
    Applier.apply(cp, q.target, q.changes)
    check("24. BodyHair-only change preserves third-party custom skinTextureName",
        cp._hv._bodyHair == 0 and cp._hv._skinTextureName == "ModCustomSkin_77")
end

print(string.format("\nSummary: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
