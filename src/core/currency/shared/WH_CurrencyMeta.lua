-- WinterHome Core: authoritative registry for all 6 server currencies, aliases, and icon paths.
-- All player-facing names resolve via getText() from Translate/{CN,CH,EN}/IG_UI.json.
WH_CurrencyMeta = WH_CurrencyMeta or {}
local M = WH_CurrencyMeta

local ICON_ROOT = "media/textures/WinterHomeCore/Currency/"

M.ORDER = {
    "coins",
    "mew_coins",
    "guild_contrib",
    "casino_chips",
    "recipe_pages",
    "research_data",
}

M.DEFS = {
    coins = {
        id = "coins",
        nameKey = "IGUI_WH_Currency_coins",
        fallbackName = "Winter Coins",
        icon = ICON_ROOT .. "Journal_Coin.png",
        color = {0.91, 0.73, 0.35},
    },
    mew_coins = {
        id = "mew_coins",
        nameKey = "IGUI_WH_Currency_mew_coins",
        fallbackName = "Mew Coins",
        icon = ICON_ROOT .. "Journal_Coin.png",
        color = {0.95, 0.62, 0.74},
    },
    guild_contrib = {
        id = "guild_contrib",
        nameKey = "IGUI_WH_Currency_guild_contrib",
        fallbackName = "Guild Contribution",
        icon = ICON_ROOT .. "Journal_Coin.png",
        color = {0.43, 0.67, 0.89},
    },
    casino_chips = {
        id = "casino_chips",
        nameKey = "IGUI_WH_Currency_casino_chips",
        fallbackName = "Casino Chips",
        icon = ICON_ROOT .. "Journal_Coin.png",
        color = {0.75, 0.54, 0.88},
    },
    recipe_pages = {
        id = "recipe_pages",
        nameKey = "IGUI_WH_Currency_recipe_pages",
        fallbackName = "Recipe Pages",
        icon = ICON_ROOT .. "pages.png",
        color = {0.88, 0.70, 0.36},
    },
    research_data = {
        id = "research_data",
        nameKey = "IGUI_WH_Currency_research_data",
        fallbackName = "Research Points",
        icon = ICON_ROOT .. "research.png",
        color = {0.58, 0.76, 0.36},
    },
}

local ALIASES = {
    -- coins
    coins = "coins",
    coin = "coins",
    wintercoins = "coins",
    yesemarket = "coins",
    winter = "coins",
    -- mew_coins
    mew_coins = "mew_coins",
    mewcoins = "mew_coins",
    mew = "mew_coins",
    -- guild_contrib
    guild_contrib = "guild_contrib",
    guildcontrib = "guild_contrib",
    guildcontribution = "guild_contrib",
    contribution = "guild_contrib",
    -- casino_chips
    casino_chips = "casino_chips",
    casinochips = "casino_chips",
    chips = "casino_chips",
    casino_bonus = "casino_chips",
    -- recipe_pages
    recipe_pages = "recipe_pages",
    recipepages = "recipe_pages",
    whg_recipe_pages = "recipe_pages",
    pages = "recipe_pages",
    -- research_data
    research_data = "research_data",
    researchdata = "research_data",
    whg_research_data = "research_data",
    research = "research_data",
}

function M.normalize(rawId)
    if type(rawId) ~= "string" or rawId == "" then return nil end
    if M.DEFS[rawId] then return rawId end
    return ALIASES[string.lower(rawId)]
end

function M.get(rawId)
    local id = M.normalize(rawId)
    return id and M.DEFS[id] or nil
end

function M.isValid(rawId)
    return M.normalize(rawId) ~= nil
end

function M.iconPath(rawId)
    local def = M.get(rawId)
    return def and def.icon or nil
end

function M.getIconTexture(rawId)
    local path = M.iconPath(rawId)
    if not path or type(getTexture) ~= "function" then return nil end
    return getTexture(path)
end

function M.getDisplayName(rawId)
    local def = M.get(rawId)
    if not def then return tostring(rawId or "") end
    if type(getText) == "function" then
        local ok, txt = pcall(getText, def.nameKey)
        if ok and type(txt) == "string" and txt ~= "" and txt ~= def.nameKey then
            return txt
        end
    end
    return def.fallbackName
end

function M.all()
    local list = {}
    for i = 1, #M.ORDER do
        list[i] = M.DEFS[M.ORDER[i]]
    end
    return list
end

return M
