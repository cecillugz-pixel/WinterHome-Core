require "MewrenTrading/ui/page_registry"
local Grid = require "MewrenTrading/ui/components/catalogue_grid"
YeseMarket = YeseMarket or {}
local function integer(v) return math.max(0, math.floor(tonumber(v) or 0)) end
local iconNameCache, textureCache = {}, {}
local function translated(text, key, fallback)
    local rawKey = tostring(key or "")
    local value = text(rawKey)
    if value ~= "" and value ~= "IGUI_YeseMarket_" .. rawKey then
        return value
    end
    return fallback or "--"
end

local function animalName(text, row)
    return translated(text, row and row.name, "--")
end

local function animalSex(text, row)
    if row == nil or tostring(row.sex or "") == "" then return "--" end
    return translated(text, "AnimalSex_" .. tostring(row.sex), "--")
end

local function animalBreed(row)
    if row == nil or tostring(row.breed or "") == "" then return "--" end
    if getTextOrNull then
        local ok, value = pcall(function() return getTextOrNull("IGUI_Breed_" .. tostring(row.breed)) end)
        if ok and value ~= nil and tostring(value) ~= "" then return tostring(value) end
    end
    return tostring(row.breed)
end

local function animalIcon(row)
    if type(row) ~= "table" then return nil end
    local identity = table.concat({ tostring(row.species or ""), tostring(row.breed or ""), tostring(row.sex or "") }, "|")
    if iconNameCache[identity] == nil then
        local iconName = false
        local speciesDefinitions = AnimalDefinitions and AnimalDefinitions.breeds
                and AnimalDefinitions.breeds[tostring(row.species or "")] or nil
        local breed = speciesDefinitions and speciesDefinitions.breeds
                and speciesDefinitions.breeds[tostring(row.breed or "")] or nil
        if breed ~= nil then
            if row.sex == "female" then iconName = breed.invIconFemale or false end
            if row.sex == "male" then iconName = breed.invIconMale or false end
        end
        iconNameCache[identity] = iconName
    end
    local iconName = iconNameCache[identity]
    if iconName == false or iconName == nil or not getTexture then return nil end
    if textureCache[iconName] == nil then
        local ok, texture = pcall(getTexture, iconName)
        textureCache[iconName] = ok and texture or false
    end
    return textureCache[iconName] ~= false and textureCache[iconName] or nil
end


local function create(context)
    return Grid.Create(context, {
        title = "Animals_Title",
        rows = function(snapshot, ctx)
            local result = {}
            for _, row in ipairs(snapshot.animals or {}) do
                if type(row) == "table" and tostring(row.id or "") ~= "" then
                    result[#result + 1] = { id = row.id, raw = row, name = animalName(ctx.text, row), texture = animalIcon(row),
                        price = integer(row.marketPrice or row.basePrice), description = animalSex(ctx.text, row) .. " / " .. animalBreed(row),
                        badge = ctx.text("Market_Rotation") }
                end
            end
            return result
        end,
        command = function(row) return "BuyAnimal", { id = row.id } end,
    })
end
YeseMarket.UIPageRegistry.Register("animals", create)
return { Create = create }
