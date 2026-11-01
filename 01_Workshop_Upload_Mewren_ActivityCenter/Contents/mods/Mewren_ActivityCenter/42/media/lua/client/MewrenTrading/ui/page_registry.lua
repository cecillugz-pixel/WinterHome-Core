YeseMarket = YeseMarket or {}
if YeseMarket.UIPageRegistryLoaded then
    return YeseMarket.UIPageRegistry
end
YeseMarket.UIPageRegistryLoaded = true

local Registry = {
    factories = {},
    order = {},
}
YeseMarket.UIPageRegistry = Registry

local function normalizedId(pageId)
    local value = tostring(pageId or "")
    if value == "" then
        return nil
    end
    return value
end

function Registry.Register(pageId, factory)
    local id = normalizedId(pageId)
    if not id then
        error("page id is required")
    end
    if type(factory) ~= "function" then
        error("page factory must be a function: " .. id)
    end
    if Registry.factories[id] ~= nil then
        error("duplicate page id already registered: " .. id)
    end
    Registry.factories[id] = factory
    table.insert(Registry.order, id)
end

function Registry.Create(pageId, context)
    local id = normalizedId(pageId)
    local factory = id and Registry.factories[id] or nil
    if not factory then
        return nil, "unknown page id not registered: " .. tostring(id or pageId)
    end
    local page = factory(context)
    if not page then
        return nil, "page factory returned nil: " .. id
    end
    page.pageId = id
    return page, nil
end

function Registry.Has(pageId)
    local id = normalizedId(pageId)
    return id ~= nil and Registry.factories[id] ~= nil
end

function Registry.Ids()
    local result = {}
    for index, pageId in ipairs(Registry.order) do
        result[index] = pageId
    end
    return result
end

return Registry
