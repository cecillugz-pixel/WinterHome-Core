-- Public, data-only banner protocol. No task configuration or reward mutation.
local B={MODULE="MewrenBanner",SOUND="MewrenBannerTaskV2",SOUND_FILE="media/sound/MewrenUI/task-notification-v2.wav",FADE_IN=120,FADE_OUT=360,HOLD=3000,REWARD_HOLD=3000}
-- Build fallback codepoints at runtime, never non-ASCII Lua string literals.
local wideCharacters=pcall(string.char,256)
local function unicode(points)
    local out={}
    for _,n in ipairs(points) do
        if wideCharacters then out[#out+1]=string.char(n)
        elseif n<128 then out[#out+1]=string.char(n)
        elseif n<2048 then out[#out+1]=string.char(192+math.floor(n/64),128+n%64)
        else out[#out+1]=string.char(224+math.floor(n/4096),128+math.floor(n/64)%64,128+n%64) end
    end
    return table.concat(out)
end
local fallback={
    ["new"]=unicode({26032,20219,21153,65306}),
    ["complete"]=unicode({20219,21153,24050,23436,25104,65306}),
    ["reward"]=unicode({39046,21462,22870,21169,65306}),
    ["winter"]=unicode({20908,26085,24065}),
    ["mew"]=unicode({21941,21941,24065}),
    ["bonus"]=unicode({22870,21169,31609,30721}),
    ["chips"]=unicode({31609,30721}),
    ["separator"]=unicode({12289}),
}
function B.text(key)
    local id="IGUI_MewrenBanner_"..key
    local value=getText and getText(id)
    return value and value~="" and value~=id and value or fallback[key] or ""
end
function B.prefix(kind) return B.text(kind) end
function B.top(height) return math.max(24,math.floor(height*.18)-40) end
function B.clean(value)
    if type(value)=="table" then value=value.CN or value.CH or "" end
    return tostring(value or ""):gsub("[%c]"," ")
end
function B.alpha(elapsed,hold)
    hold=hold or B.HOLD
    if elapsed<0 then return 0 end
    if elapsed<B.FADE_IN then return elapsed/B.FADE_IN end
    if elapsed<B.FADE_IN+hold then return 1 end
    return math.max(0,1-(elapsed-B.FADE_IN-hold)/B.FADE_OUT)
end
function B.sound(kind) return true end
local function itemName(id)
    if getItemNameFromFullType then
        local ok,name=pcall(getItemNameFromFullType,id)
        if ok and name and name~=id then return name end
    end
    local ok,name=pcall(function()
        local m=getScriptManager and getScriptManager() or (ScriptManager and ScriptManager.instance)
        local script=m and ((m.FindItem and m:FindItem(id)) or (m.getItem and m:getItem(id)) or
            (m.getSpecificItem and m:getSpecificItem(id)))
        return script and script:getDisplayName()
    end)
    return ok and name or nil
end
function B.label(entry)
    return B.clean(entry.customName or (entry.item and itemName(entry.item)) or
        (entry.labelKey and B.text(entry.labelKey)) or entry.label or entry.item)
end
-- Convert both journal reward shapes and resolved event bundles to plain data.
function B.rewards(rewards)
    local result={}
    local function add(r)
        if type(r)~="table" then return end
        local currency=r.currency
        local amount=tonumber(r.amount)
        if type(currency)=="table" then amount=tonumber(currency.amount);currency=currency.type end
        if not amount or amount~=amount or amount<=0 or amount==math.huge then return end
        local name,labelKey
        if currency=="YeseMarket" or currency=="WinterCoins" then labelKey="winter"
        elseif currency=="MewCoins" then labelKey="mew"
        elseif currency=="CasinoChips" then labelKey="chips"
        elseif r.provider=="casino_bonus" then labelKey="bonus"
        elseif r.provider=="casino_ticket" then
            local ticketIds={lucky="KnoxGamble.TicketLucky",sevens="KnoxGamble.TicketSevens",
                gold="KnoxGamble.TicketGold",jackpot="KnoxGamble.TicketJackpot"}
            name=r.label or itemName(ticketIds[r.ticketType or "lucky"] or ticketIds.lucky) or "Scratch Ticket"
        elseif r.provider=="skin_unlock" then name=r.label or "Crimson Requiem Skin"
        elseif r.item then name=itemName(r.item) or r.label or r.item
        else name=r.label or currency or r.provider end
        if labelKey then name=B.text(labelKey) end
        if name and name~="" then result[#result+1]={label=B.clean(name),labelKey=labelKey,amount=amount,item=r.item,customName=r.ticketName} end
    end
    if type(rewards)=="table" then
        if rewards.currency or rewards.items then
            if rewards.currency then add({currency=rewards.currency}) end
            for _,r in ipairs(rewards.items or {}) do add(r) end
        else for _,r in ipairs(rewards) do add(r) end end
    end
    return result
end
function B.rewardText(entries)
    local parts={}
    for _,r in ipairs(entries or {}) do
        if type(r)=="table" and type(r.label)=="string" and type(r.amount)=="number" and r.amount>0 then
            parts[#parts+1]=B.label(r).."x"..tostring(r.amount)
        end
    end
    return B.prefix("reward")..table.concat(parts,B.text("separator"))
end
return B
