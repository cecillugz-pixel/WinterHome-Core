require "MewrenTrading/server_runtime"
require "MewrenTrading/trait_service"
require "MewrenTrading/trait_rules"
if YeseMarketServer.TraitRestoreLoaded then return end
YeseMarketServer.TraitRestoreLoaded = true

local S, T = YeseMarketServer, YeseMarket.Traits
local C = S.Const
local MAX_TRAITS = 2048

local function restorePrice()
    return math.max(1,math.min(999999,math.floor(tonumber(C.TRAIT_RESTORE_PRICE) or 1000)))
end

-- Read every native trait, including free/profession/granted traits. The shop's
-- removable-trait list deliberately excludes some of those and is not a backup.
local function currentTraits(player)
    local ok, result = pcall(function()
        local traits = player:getCharacterTraits()
        local list = traits:getKnownTraits()
        local rows, seen = {}, {}
        for i = 0, list:size() - 1 do
            local value = list:get(i)
            local def, traitType, id = T.ResolveTrait(value)
            assert(def and traitType and id, "unresolved owned trait")
            if not seen[id] then
                seen[id] = true
                rows[#rows + 1] = { id=id, def=def, type=traitType }
            end
            assert(#rows <= MAX_TRAITS, "too many traits")
        end
        table.sort(rows, function(a,b) return a.id < b.id end)
        return rows
    end)
    return ok and result or nil
end

local function savedTraits(snapshot)
    if type(snapshot) ~= "table" or snapshot.schema ~= 1 or type(snapshot.ids) ~= "table" then return nil end
    local rows, seen = {}, {}
    for _, value in ipairs(snapshot.ids) do
        if type(value) ~= "string" or #rows >= MAX_TRAITS then return nil end
        local def, traitType, id = T.ResolveTrait(value)
        if not def or not traitType or not id or seen[id] then return nil end
        seen[id] = true
        rows[#rows + 1] = { id=id, def=def, type=traitType }
    end
    table.sort(rows, function(a,b) return a.id < b.id end)
    return rows
end

local LOSS_PER_RESTORE = 2
local LOSS_RULE = "all_positive_2_v1"

local function isPositive(info)
    return type(info)=="table" and (tonumber(info.cost) or 0)>0
end

local function eligibleLossRows(rows)
    local result = {}
    for _,row in ipairs(rows) do
        local info = T.TraitInfo(row.id)
        if isPositive(info) then
            result[#result+1]=row
        end
    end
    return result
end

local function prepareRestore(snapshot,rows)
    -- Every saved positive trait is eligible, regardless of where it came from.
    local pool = eligibleLossRows(rows)
    local savedShop = type(snapshot.shopTraits)=="table" and snapshot.shopTraits or {}
    local lost, lostSet, lostShopCount = {}, {}, 0
    for _=1,math.min(LOSS_PER_RESTORE,#pool) do
        -- Native RNG runs only after confirmation and all payment prechecks.
        local selected = table.remove(pool,ZombRand(#pool)+1)
        lost[#lost+1]=selected.id; lostSet[selected.id]=true
        if savedShop[selected.id]==true then lostShopCount=lostShopCount+1 end
    end
    local target,ids,shop = {},{},{}
    for _,row in ipairs(rows) do
        if not lostSet[row.id] then
            target[#target+1]=row; ids[#ids+1]=row.id
            if savedShop[row.id]==true then shop[row.id]=true end
        end
    end
    local replacement={schema=1, revision=math.max(0,math.floor(tonumber(snapshot.revision) or 0))+1,
        storedDay=snapshot.storedDay or 0, ids=ids, shopTraits=shop,
        shopCount=math.max(0,math.floor(tonumber(snapshot.shopCount) or 0)-lostShopCount),
        lastRestoredDay=math.floor(S.CurrentDay()), lastLostTraits=lost}
    return {target=target,snapshot=replacement,lost=lost}
end

local function revision(data)
    local snapshot = data.traitRestoreSnapshot
    return math.max(0, math.floor(tonumber(type(snapshot)=="table" and snapshot.revision) or 0))
end

function S.TraitRestorePlayerState(player, data)
    data = data or S.PlayerData(player)
    local snapshot = data.traitRestoreSnapshot
    local has = type(snapshot)=="table" and snapshot.schema==1 and type(snapshot.ids)=="table"
    local rows = {}
    if has then
        for _, id in ipairs(snapshot.ids) do
            local info = T.TraitInfo(id)
            rows[#rows + 1] = info or {id=id, name=id}
        end
    end
    local lossCount = 0
    if has then
        -- Reuse the public trait metadata above; state sync must not resolve
        -- the full saved list two more times just to display this count.
        for _,info in ipairs(rows) do
            if isPositive(info) then lossCount=lossCount+1 end
        end
        lossCount=math.min(LOSS_PER_RESTORE,lossCount)
    end
    return { hasSnapshot=has, revision=revision(data), count=#rows, traits=rows,
        storedDay=has and snapshot.storedDay or 0, cost=restorePrice(),
        lossCount=lossCount, lossRule=LOSS_RULE }
end

local function ready(player, args, requireConfirm)
    if not S.IsPlayerObject(player) then return nil end
    if C.TRAIT_SHOP_ENABLED ~= true then S.Reply(player,"TraitShopDisabled"); return nil end
    local alive, dead = pcall(function() return player:isDead() end)
    if not alive or dead then S.Reply(player,"TraitRestoreInvalid"); return nil end
    args = S.CommandArgs(args)
    local data = S.PlayerData(player)
    if (requireConfirm and args.confirm ~= true) or tonumber(args.revision) ~= revision(data) then
        S.Reply(player,"TraitRestoreChanged",nil,{player=true}); return nil
    end
    if type(data.traitRollPending)=="table" then
        S.Reply(player,"TraitRestorePending",nil,{player=true}); return nil
    end
    return data
end

function S.StoreTraitSnapshot(player, args)
    local data = ready(player,args)
    if not data then return end
    local rows = currentTraits(player)
    if not rows then S.Reply(player,"TraitRestoreInvalid"); return end
    if S.NormalizeTraitShopCount then S.NormalizeTraitShopCount(player,data) end
    local ids, owned, shop = {}, {}, {}
    for _, row in ipairs(rows) do ids[#ids+1]=row.id; owned[row.id]=true end
    for id, value in pairs(data.traitShopAddedTraits or {}) do
        if value==true and owned[id] then shop[id]=true end
    end
    -- Replace the complete snapshot. Never union traits from successive lives.
    data.traitRestoreSnapshot = { schema=1, revision=revision(data)+1,
        storedDay=math.floor(S.CurrentDay()), ids=ids, shopTraits=shop,
        shopCount=math.max(0,math.floor(tonumber(data.traitShopAddedCount) or 0)) }
    S.Transmit(S.PlayerKey(player))
    S.Reply(player,"TraitRestoreStored",{tostring(#ids)},{player=true})
end

local function hasTrait(player, row)
    return player:getCharacterTraits():get(row.type)==true
end

-- Trait restoration never calls applyTraitSkillLevels or AddXP. Adjust only
-- trait flags and XP rate modifiers, so replay cannot grant starting skill XP.
local function changeTrait(player, row, add)
    local traits = player:getCharacterTraits()
    if add then traits:add(row.type) else traits:remove(row.type) end
    assert(hasTrait(player,row)==add,"trait flag did not change: "..row.id)
    local ok, err = pcall(function() player:modifyTraitXPBoost(row.type,not add) end)
    if not ok then
        if add then traits:remove(row.type) else traits:add(row.type) end
        error(err)
    end
end

local function matches(player, rows)
    local current = currentTraits(player)
    if not current or #current~=#rows then return false end
    for i,row in ipairs(rows) do if current[i].id~=row.id then return false end end
    return true
end

local function sync(player)
    if SyncXp then pcall(SyncXp,player) end
    if sendSyncPlayerFields then pcall(sendSyncPlayerFields,player,0x02) end
end

function S.RestoreTraitSnapshot(player,args)
    local data = ready(player,args,true)
    if not data then return end
    local snapshot = data.traitRestoreSnapshot
    if type(snapshot)~="table" then S.Reply(player,"TraitRestoreEmpty"); return end
    -- Preflight ALL saved and current definitions before removing anything.
    local target, before = savedTraits(snapshot), currentTraits(player)
    if not target or not before then S.Reply(player,"TraitRestoreInvalid",nil,{player=true}); return end
    local price = restorePrice()
    if tonumber(S.CommandArgs(args).cost) ~= price then
        S.Reply(player,"TraitRestorePriceChanged",{tostring(price)},{player=true}); return
    end
    if S.CommandArgs(args).lossRule~=LOSS_RULE then
        S.Reply(player,"TraitRestoreRuleChanged",nil,{player=true}); return
    end
    if (tonumber(data.coins) or 0)<price then
        S.Reply(player,"TraitRestoreNoMoney",{tostring(price)},{player=true}); return
    end
    local prepared, plan = pcall(prepareRestore,snapshot,target)
    if not prepared then
        print("[MewrenMarket][TraitRestore] penalty preparation failed: "..tostring(plan))
        S.Reply(player,"TraitRestoreInvalid",nil,{player=true}); return
    end
    if not S.Pay(player,price) then
        S.Reply(player,"TraitRestoreNoMoney",{tostring(price)},{player=true}); return
    end
    target=plan.target
    local changes = {}
    local ok, err = pcall(function()
        -- Every fresh confirmation restores the full set, even when the
        -- character currently matches the backup. Revision guards handle retries.
        for _,row in ipairs(before) do
            changeTrait(player,row,false); changes[#changes+1]={row=row,add=false}
        end
        for _,row in ipairs(target) do
            changeTrait(player,row,true); changes[#changes+1]={row=row,add=true}
        end
        assert(matches(player,target),"restored set differs from snapshot")
    end)
    if not ok then
        local rollbackOk = true
        for i=#changes,1,-1 do
            local change=changes[i]
            local undone=pcall(changeTrait,player,change.row,not change.add)
            if not undone then rollbackOk=false end
        end
        -- The entire fee is returned if native trait application fails.
        S.AddCoins(player,price)
        sync(player)
        print("[MewrenMarket][TraitRestore] failed account="..tostring(S.PlayerKey(player)).." rollback="..tostring(rollbackOk and matches(player,before)).." error="..tostring(err))
        S.Reply(player,"TraitRestoreInvalid",nil,{player=true}); return
    end
    local shop = {}
    for id,value in pairs(plan.snapshot.shopTraits) do if value==true then shop[id]=true end end
    data.traitShopAddedTraits = shop
    data.traitShopAddedCount = plan.snapshot.shopCount
    if S.NormalizeTraitShopCount then S.NormalizeTraitShopCount(player,data) end
    -- The post-penalty snapshot becomes authoritative immediately. A future
    -- restore/relog cannot recover lost IDs even without pressing Save again.
    plan.snapshot.shopCount=data.traitShopAddedCount
    data.traitRestoreSnapshot=plan.snapshot
    if S.RecordPlayerFlow then
        S.RecordPlayerFlow(player,"out","trait_restore","YeseMarket.TraitRestore",1,price,{labelKey="TraitRestoreRecover",traits=#target,lostTraits=plan.lost})
    end
    sync(player)
    S.Transmit(S.PlayerKey(player))
    S.Reply(player,"TraitRestoreDone",{tostring(#target),tostring(price),tostring(#plan.lost)},{player=true})
end
