-- Shared reward-bundle settlement for activities and campaigns.
MACE_Rewards = MACE_Rewards or {}
local R = MACE_Rewards

function R.preview(rewards)
    local result={}
    for _,r in ipairs(rewards or {}) do
        local item=r.item
        if r.provider=="casino_ticket" then
            local icons={lucky="KnoxGamble.TicketLucky",sevens="KnoxGamble.TicketSevens",
                gold="KnoxGamble.TicketGold",jackpot="KnoxGamble.TicketJackpot"}
            item=icons[r.ticketType or "lucky"]
        end
        result[#result+1]={item=item,amount=r.amount,currency=r.currency,provider=r.provider,
            label=r.ticketName or r.label}
    end
    return result
end

function R.isBundle(rewards)
    for _, reward in ipairs(rewards) do
        if reward.provider or reward.vehicleScripts or (reward.currency and #rewards > 1) then return true end
    end
    return false
end

function R.resolve(rewards)
    local resolved = {}
    for _, reward in ipairs(rewards) do
        local copy = {}
        for key, value in pairs(reward) do
            if key ~= "vehicleScripts" then copy[key] = value end
        end
        if reward.vehicleScripts then
            local market = YeseMarketServer
            if not market or type(market.GetVehicleScript) ~= "function" then
                return nil, "item_error"
            end
            local available = {}
            for _, script in ipairs(reward.vehicleScripts) do
                local ok, vehicle = pcall(market.GetVehicleScript, script)
                if ok and vehicle then available[#available + 1] = script end
            end
            if #available == 0 then return nil, "vehicle_pool_empty" end
            local index = ZombRand and (ZombRand(#available) + 1) or math.random(#available)
            copy.vehicleScript = available[index]
        end
        resolved[#resolved + 1] = copy
    end
    return resolved
end

function R.create(rewards)
    local resolved, code = R.resolve(rewards)
    if not resolved then return nil, code end
    return {kind="reward_bundle", rewards=resolved, at=getTimestamp()}
end

-- Activity-only ownership provider. The ItemCollection mod owns the permanent
-- SteamID ledger; this adapter never issues an actual Base.Katana.
local skinProvider={
    lookup=function(player,key)
        local ledger=WinterHomeSkinLedger
        if not ledger or type(ledger.hasByPlayer)~="function" then return "review" end
        local ok,has=pcall(ledger.hasByPlayer,player,"winterhome.katana.crimson_requiem")
        if not ok then return "review" end
        return has and "done" or "unpaid"
    end,
    grant=function(player,key,reward)
        local ledger=WinterHomeSkinLedger
        if not ledger or type(ledger.grantSkinForPlayer)~="function"
            or reward.skinID~="winterhome.katana.crimson_requiem" then return false end
        local ok,granted=pcall(ledger.grantSkinForPlayer,player,reward.skinID,
            reward.source or "halloween_2026",reward.reference or "night_patrol_300")
        if not ok or not granted then return false end
        return true,{skinID=reward.skinID,grantKey=key}
    end,
}
local function provider(name)
    if name=="skin_unlock" then return skinProvider end
    local quest=MewrenCasino and MewrenCasino.Quest
    if quest and quest.install then pcall(quest.install) end
    local rewards=require "MewrenActivity/Mainline/MML_Rewards"
    return rewards.providers[name]
end
local function providerSlots(player,event,state)
    local account=require("MewrenActivity/MAC_Transport").rewardAccountId(player)
    if not account then return nil end
    local result={}
    for index,reward in ipairs(state.rewards) do
        if reward.provider then
            local count=reward.provider=="casino_ticket" and reward.amount or 1
            for unit=1,count do
                local key="activity:"..account..":"..event.id..":"..index..":"..unit
                if state.providerRef then key=key..":claim:"..state.providerRef end
                result[#result+1]={key=key,provider=provider(reward.provider),
                    reward={amount=reward.provider=="casino_ticket" and 1 or reward.amount,
                        ticketType=reward.ticketType,skinID=reward.skinID,
                        source=reward.source,reference=reward.reference}}
            end
        end
    end
    return result
end
function R.preflight(player,event,state,grant)
    local slots=providerSlots(player,event,state)
    if not slots then return false,"bank_unavailable" end
    for _,slot in ipairs(slots) do
        if not slot.provider then return false,"bank_unavailable" end
        local ok,status=pcall(slot.provider.lookup,player,slot.key)
        if not ok or (status~="done" and status~="unpaid") then return false,"bank_unavailable" end
    end
    local items={}
    for _,reward in ipairs(state.rewards) do
        if reward.currency and not state.currencyDone then
            local ok,code=grant(player,event,{reward},true)
            if not ok then return false,code end
        elseif not reward.currency and not reward.provider and not state.itemsDone then items[#items+1]=reward end
    end
    if #items>0 then return grant(player,event,items,true) end
    return true
end
-- A successful balance payment survives a later item failure. Retries use the
-- same resolved rewards and skip completed components. Legacy uncertain balance
-- records remain blocked by the callers instead of being interpreted as unpaid.
function R.grant(player, event, state, grant)
    local hasProvider=false
    for _,reward in ipairs(state.rewards) do if reward.provider then hasProvider=true;break end end
    if hasProvider then
        local ready,code=R.preflight(player,event,state,grant)
        if not ready then return false,code end
    end
    local currency, items = nil, {}
    for _, reward in ipairs(state.rewards) do
        if reward.currency then currency = reward elseif not reward.provider then items[#items + 1] = reward end
    end
    if state.currencyUncertain then return false, "bank_unavailable" end
    if currency and not state.currencyDone then
        local ok, code = grant(player, event, {currency}, true)
        if not ok then return false, code end
    end
    if #items > 0 and not state.itemsDone then
        local ok, code = grant(player, event, items, true)
        if not ok then return false, code end
    end
    if currency and not state.currencyDone then
        state.currencyUncertain = true
        local ok, code, uncertain = grant(player, event, {currency})
        if not ok then
            if not uncertain then state.currencyUncertain = nil end
            return false, code
        end
        state.currencyDone = true
        state.currencyUncertain = nil
    end
    if #items > 0 and not state.itemsDone then
        local ok, code = grant(player, event, items)
        if not ok then return false, code end
        state.itemsDone = true
    end
    -- Providers own durable idempotent receipts, including scratch-ticket registries.
    -- Repeating a claim after a partial failure never reissues a paid slot.
    for _,slot in ipairs(providerSlots(player,event,state) or {}) do
        local ok,status=pcall(slot.provider.lookup,player,slot.key)
        if not ok then return false,"bank_unavailable" end
        if status~="done" then
            if status~="unpaid" then return false,"bank_unavailable" end
            local accepted,paid=pcall(slot.provider.grant,player,slot.key,slot.reward)
            if not accepted or not paid then
                local checked,current=pcall(slot.provider.lookup,player,slot.key)
                if not checked or current~="done" then return false,"bank_unavailable" end
            end
        end
    end
    return true
end

return R
