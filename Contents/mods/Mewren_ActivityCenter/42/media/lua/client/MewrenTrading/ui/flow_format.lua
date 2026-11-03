if isServer() and not isClient() then return end
require "MewrenTrading/furniture_catalog"

local F = {}

function F.text(key, ...)
    local full = "IGUI_YeseMarket_" .. key
    local template = getTextOrNull and getTextOrNull(full) or getText(full)
    return string.format(tostring(template or key), ...)
end

function F.typeText(row)
    local key = "IGUI_YeseMarket_IndexFlow_" .. tostring(row.kind or "") .. "_" .. tostring(row.direction or "out")
    local value = getTextOrNull and getTextOrNull(key) or getText(key)
    if value and value ~= key then return value end
    return getText("IGUI_YeseMarket_IndexFlow_Other")
end

function F.detail(row)
    row = type(row) == "table" and row or {}
    if row.mewLedger then
        return getText("IGUI_YeseMarket_MewFlowDetail",tostring(row.reason or ""),tostring(row.operator or ""),tostring(row.balance or 0))
    end
    if row.kind == "furniture" then
        local fullType = tostring(row.item or "")
        local catalog = YeseMarket.FurnitureCatalog
        local name = nil
        if catalog ~= nil and catalog.DisplayNameForId ~= nil then
            local ok, resolved = pcall(catalog.DisplayNameForId, fullType)
            local spriteName = catalog.SpriteNameFromCatalogId ~= nil and catalog.SpriteNameFromCatalogId(fullType) or nil
            if ok and resolved ~= nil and tostring(resolved) ~= "" and tostring(resolved) ~= fullType
                    and tostring(resolved) ~= spriteName then
                name = tostring(resolved)
            end
        end
        name = name or getText("IGUI_YeseMarket_Furniture_Unnamed")
        local amount = math.max(0, math.floor(tonumber(row.amount) or 0))
        if amount > 1 then name = name .. " x" .. tostring(amount) end
        return name
    end
    if row.kind == "questReward" then
        -- Older records embedded a server-localized sentence. Recover its quoted title.
        local title = row.questTitle or tostring(row.label or ""):match('"([^"]+)"') or row.label or ""
        return F.text("FlowQuestDetail", tostring(title), tostring(row.coins or 0))
    end
    if row.kind == "zombie_kill_reward" then
        return F.text("FlowKillDetail", tostring(row.amount or 0))
    end
    if row.kind == "fuel" then
        local units = string.format("%.3f", math.max(0, tonumber(row.amount) or 0)):gsub("0+$", ""):gsub("%.$", "")
        return string.format(getText("IGUI_YeseMarket_AccountAdmin_FuelDetail"), units)
    end
    local parts = {}
    for _, item in ipairs(type(row.items) == "table" and row.items or {}) do
        local id = tostring(item.item or "")
        parts[#parts + 1] = tostring(YeseMarket.ItemDisplayName(id, id)) .. " x" .. tostring(item.amount or 0)
    end
    local detail = table.concat(parts, ", ")
    if detail == "" then
        detail = tostring(row.label or "")
        if detail == "" and row.labelKey then
            local key = "IGUI_YeseMarket_" .. row.labelKey
            local translated = getTextOrNull and getTextOrNull(key) or getText(key)
            if translated and translated ~= key then detail = translated end
        end
        if detail == "" and row.item and row.item ~= "" then
            detail = tostring(YeseMarket.ItemDisplayName(row.item, row.item))
        end
        local amount = math.max(0, math.floor(tonumber(row.amount) or 0))
        if amount > 1 or row.kind == "trade" or row.kind == "buy_order" then
            detail = detail .. " x" .. tostring(amount)
        end
    end
    if row.peer and row.peer ~= "" then detail = detail .. "  " .. row.peer end
    return detail
end

function F.parties(row)
    if row.mewLedger then return getText("IGUI_YeseMarket_MewFlowBalances",tostring(row.oldBalance or 0),tostring(row.balance or 0)) end
    if row.seller or row.buyer then
        local seller, buyer = row.seller or "--", row.buyer or "--"
        if seller == "SatouShop.System" then seller = F.text("FlowSystem") end
        if buyer == "SatouShop.System" then buyer = F.text("FlowSystem") end
        return F.text("FlowParties", seller, buyer)
    end
    return ""
end

return F
