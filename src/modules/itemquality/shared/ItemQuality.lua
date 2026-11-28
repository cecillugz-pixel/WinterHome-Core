-- WinterHome Core: presentation-neutral item quality registry.
local Q = {}
local colors = {
    [2] = {0.58, 0.76, 0.36},
    [3] = {0.43, 0.67, 0.89},
    [4] = {0.75, 0.54, 0.88},
    [5] = {0.91, 0.73, 0.35},
    [6] = {0.90, 0.38, 0.33},
}
local fixed, resolvers, ordered = {}, {}, {}
local function valid(t)
    return type(t) == "number" and t >= 1 and t <= 6 and t % 1 == 0
end
function Q.registerItem(fullType, tier)
    assert(type(fullType) == "string" and fullType ~= "" and valid(tier), "invalid item quality registration")
    assert(fixed[fullType] == nil or fixed[fullType] == tier, "conflicting quality: " .. fullType)
    fixed[fullType] = tier
end
function Q.registerResolver(id, resolver)
    assert(type(id) == "string" and id ~= "" and type(resolver) == "function", "invalid quality resolver")
    if not resolvers[id] then
        ordered[#ordered + 1] = id
        table.sort(ordered)
    end
    resolvers[id] = resolver
end
function Q.getTier(item)
    if not item or not item.getFullType then return nil end
    local ok, ft = pcall(item.getFullType, item)
    if not ok or type(ft) ~= "string" then return nil end
    if fixed[ft] then return fixed[ft] end
    for _, id in ipairs(ordered) do
        local success, tier = pcall(resolvers[id], item, ft)
        if success and valid(tier) then return tier end
    end
    return nil
end
function Q.hasTier(item) return Q.getTier(item) ~= nil end
function Q.getColor(tier)
    local c = valid(tier) and colors[tier] or nil
    if c then return {c[1], c[2], c[3]} end
    return nil -- Tier 1 and unknown items always retain native text color.
end
function Q.getItemColor(item) return Q.getColor(Q.getTier(item)) end
return Q
