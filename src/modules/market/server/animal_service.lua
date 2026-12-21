require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/market_rotation"
require "MewrenTrading/state_sync"

if YeseMarketServer.AnimalsLoaded then
    return
end
YeseMarketServer.AnimalsLoaded = true

local C = YeseMarketServer.Const
local P = (YeseMarket and YeseMarket.Protocol) or { S2C = {} }
local S2C = P.S2C or {}
local CATALOG_SCHEMA_VERSION = 1
local PURCHASE_GRACE_MS = 10 * 60 * 1000 -- 10 minutes restart-persistent grace on entity modData (buy -> manual claim)

local function animalShopEnabled()
    return C.ANIMAL_SHOP_ENABLED ~= false
end

-- Canonical identities and one-time migration prices. Runtime market and purchase
-- paths read only the persisted animal catalog.
local ANIMAL_SEED = {
    { id = "pig_landrace_female", species = "pig", name = "Animal_Pig", age = "young", sex = "female", animalType = "sow", breed = "landrace", price = 68 },
    { id = "pig_landrace_male", species = "pig", name = "Animal_Pig", age = "young", sex = "male", animalType = "boar", breed = "landrace", price = 62 },
    { id = "pig_largeblack_female", species = "pig", name = "Animal_Pig", age = "young", sex = "female", animalType = "sow", breed = "largeblack", price = 76 },
    { id = "pig_largeblack_male", species = "pig", name = "Animal_Pig", age = "young", sex = "male", animalType = "boar", breed = "largeblack", price = 70 },
    { id = "cow_angus_female", species = "cow", name = "Animal_Cow", age = "young", sex = "female", animalType = "cow", breed = "angus", price = 98 },
    { id = "cow_angus_male", species = "cow", name = "Animal_Cow", age = "young", sex = "male", animalType = "bull", breed = "angus", price = 93 },
    { id = "cow_simmental_female", species = "cow", name = "Animal_Cow", age = "young", sex = "female", animalType = "cow", breed = "simmental", price = 110 },
    { id = "cow_simmental_male", species = "cow", name = "Animal_Cow", age = "young", sex = "male", animalType = "bull", breed = "simmental", price = 100 },
    { id = "cow_holstein_female", species = "cow", name = "Animal_Cow", age = "young", sex = "female", animalType = "cow", breed = "holstein", price = 120 },
    { id = "cow_holstein_male", species = "cow", name = "Animal_Cow", age = "young", sex = "male", animalType = "bull", breed = "holstein", price = 105 },
    { id = "sheep_suffolk_female", species = "sheep", name = "Animal_Sheep", age = "young", sex = "female", animalType = "ewe", breed = "suffolk", price = 76 },
    { id = "sheep_suffolk_male", species = "sheep", name = "Animal_Sheep", age = "young", sex = "male", animalType = "ram", breed = "suffolk", price = 68 },
    { id = "sheep_rambouillet_female", species = "sheep", name = "Animal_Sheep", age = "young", sex = "female", animalType = "ewe", breed = "rambouillet", price = 82 },
    { id = "sheep_rambouillet_male", species = "sheep", name = "Animal_Sheep", age = "young", sex = "male", animalType = "ram", breed = "rambouillet", price = 72 },
    { id = "sheep_friesian_female", species = "sheep", name = "Animal_Sheep", age = "young", sex = "female", animalType = "ewe", breed = "friesian", price = 86 },
    { id = "sheep_friesian_male", species = "sheep", name = "Animal_Sheep", age = "young", sex = "male", animalType = "ram", breed = "friesian", price = 76 },
    { id = "chicken_rhodeisland_female", species = "chicken", name = "Animal_Chicken", age = "young", sex = "female", animalType = "hen", breed = "rhodeisland", price = 22 },
    { id = "chicken_rhodeisland_male", species = "chicken", name = "Animal_Chicken", age = "young", sex = "male", animalType = "cockerel", breed = "rhodeisland", price = 18 },
    { id = "chicken_leghorn_female", species = "chicken", name = "Animal_Chicken", age = "young", sex = "female", animalType = "hen", breed = "leghorn", price = 24 },
    { id = "chicken_leghorn_male", species = "chicken", name = "Animal_Chicken", age = "young", sex = "male", animalType = "cockerel", breed = "leghorn", price = 20 },
    { id = "rabbit_cottontail_female", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "female", animalType = "rabdoe", breed = "cottontail", price = 26 },
    { id = "rabbit_cottontail_male", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "male", animalType = "rabbuck", breed = "cottontail", price = 22 },
    { id = "rabbit_appalachian_female", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "female", animalType = "rabdoe", breed = "appalachian", price = 26 },
    { id = "rabbit_appalachian_male", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "male", animalType = "rabbuck", breed = "appalachian", price = 22 },
    { id = "rabbit_swamp_female", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "female", animalType = "rabdoe", breed = "swamp", price = 28 },
    { id = "rabbit_swamp_male", species = "rabbit", name = "Animal_Rabbit", age = "young", sex = "male", animalType = "rabbuck", breed = "swamp", price = 24 },
}

local function validCatalogPrice(value)
    local price = tonumber(value)
    local maximum = C.MAX_ADMIN_MARKET_PRICE or 999999
    if price == nil or price ~= math.floor(price) or price < 1 or price > maximum then
        return nil
    end
    return price
end

local function canonicalRecord(seed, basePrice, enabled)
    return {
        id = seed.id,
        species = seed.species,
        name = seed.name,
        age = seed.age,
        sex = seed.sex,
        animalType = seed.animalType,
        breed = seed.breed,
        basePrice = basePrice,
        enabled = enabled == true,
    }
end

local function recordsEqual(left, right)
    if type(left) ~= "table" or type(right) ~= "table" then
        return false
    end
    return left.id == right.id
            and left.species == right.species
            and left.name == right.name
            and left.age == right.age
            and left.sex == right.sex
            and left.animalType == right.animalType
            and left.breed == right.breed
            and left.basePrice == right.basePrice
            and left.enabled == right.enabled
end

local function seedById(id)
    id = tostring(id or "")
    for _, seed in ipairs(ANIMAL_SEED) do
        if seed.id == id then
            return seed
        end
    end
    return nil
end

function YeseMarketServer.AnimalCatalogData()
    local data = YeseMarketServer.DataBucket(C.ANIMAL_CATALOG_KEY)
    data.items = type(data.items) == "table" and data.items or {}
    data.schemaVersion = math.floor(tonumber(data.schemaVersion) or 0)
    data.catalogVersion = math.max(0, math.floor(tonumber(data.catalogVersion) or 0))
    return data
end

function YeseMarketServer.NormalizeAnimalCatalog()
    local data = YeseMarketServer.AnimalCatalogData()
    local source = data.items
    local previousSchemaVersion = data.schemaVersion
    local previousCatalogVersion = data.catalogVersion
    local legacyData = YeseMarketServer.DataBucket(C.ADMIN_PRICE_OVERRIDES_KEY)
    local legacy = type(legacyData.animal) == "table" and legacyData.animal or nil
    local normalized = {}
    local changed = data.schemaVersion ~= CATALOG_SCHEMA_VERSION or data.catalogVersion < 1
    local sourceCount = 0
    for _, _ in pairs(source) do
        sourceCount = sourceCount + 1
    end
    if sourceCount ~= #ANIMAL_SEED then
        changed = true
    end

    for _, seed in ipairs(ANIMAL_SEED) do
        local previous = type(source[seed.id]) == "table" and source[seed.id] or nil
        local price = previous and validCatalogPrice(previous.basePrice) or nil
        local enabled = nil
        if previous ~= nil and type(previous.enabled) == "boolean" then
            enabled = previous.enabled
        end
        if price == nil then
            price = legacy and validCatalogPrice(legacy[seed.id]) or nil
        end
        if price == nil then
            price = seed.price
        end
        if enabled == nil then
            enabled = true
        end
        local record = canonicalRecord(seed, price, enabled)
        normalized[seed.id] = record
        if not recordsEqual(previous, record) then
            changed = true
        end
    end

    if changed then
        data.items = normalized
        data.schemaVersion = CATALOG_SCHEMA_VERSION
        if data.catalogVersion < 1 then
            data.catalogVersion = 1
        end
        local persisted, persistError = pcall(function()
            YeseMarketServer.Transmit(C.ANIMAL_CATALOG_KEY)
        end)
        if not persisted then
            data.items = source
            data.schemaVersion = previousSchemaVersion
            data.catalogVersion = previousCatalogVersion
            print("[YeseMarket][AnimalCatalog] persist failed: " .. tostring(persistError))
            return false
        end
    end

    if legacy ~= nil then
        legacyData.animal = nil
        local cleared, clearError = pcall(function()
            YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
        end)
        if not cleared then
            print("[YeseMarket][AnimalCatalog] legacy override cleanup failed: " .. tostring(clearError))
            return false
        end
    end
    return true
end

function YeseMarketServer.AnimalCatalogRecord(id)
    id = YeseMarketServer.SafeTrimmedString(id, 128)
    local seed = seedById(id)
    if seed == nil then
        return nil
    end
    local raw = YeseMarketServer.AnimalCatalogData().items[id]
    local price = type(raw) == "table" and validCatalogPrice(raw.basePrice) or nil
    if price == nil or type(raw.enabled) ~= "boolean" then
        return nil
    end
    return canonicalRecord(seed, price, raw.enabled)
end

function YeseMarketServer.AnimalPublicRows()
    local rows = {}
    for _, seed in ipairs(ANIMAL_SEED) do
        local record = YeseMarketServer.AnimalCatalogRecord(seed.id)
        if record ~= nil and record.enabled == true then
            record.marketPrice = record.basePrice
            table.insert(rows, record)
        end
    end
    return YeseMarketServer.DailyMarketRows(rows, YeseMarketServer.AnimalCatalogData(),
        "animals", C.DAILY_ANIMAL_ITEM_COUNT, C.ANIMAL_CATALOG_KEY)
end

function YeseMarketServer.IsAnimalMarketActive(id)
    local _, selected = YeseMarketServer.AnimalPublicRows()
    return selected[tostring(id or "")] == true
end

local function animalAdminRows()
    local rows = {}
    for _, seed in ipairs(ANIMAL_SEED) do
        local record = YeseMarketServer.AnimalCatalogRecord(seed.id)
        if record ~= nil then
            table.insert(rows, record)
        end
    end
    return rows
end

local function sendAnimalCatalog(player, result)
    result = type(result) == "table" and result or {}
    YeseMarketServer.SendToPlayer(player, S2C.AnimalCatalogState or "AnimalCatalogState", {
        ok = result.ok == true,
        errorKey = result.errorKey,
        id = result.id,
        rows = animalAdminRows(),
        catalogVersion = YeseMarketServer.AnimalCatalogData().catalogVersion,
    })
    YeseMarketServer.StateSentInCommand = true
end

local function requireAnimalAdmin(player)
    if YeseMarketServer.CanEditAdminPrices(player) then
        return true
    end
    YeseMarketServer.Reply(player, "AdminOnly")
    YeseMarketServer.StateSentInCommand = true
    return false
end

local function publishAnimalShared(player)
    local built, payload = pcall(YeseMarketServer.BuildSharedState)
    if not built or type(payload) ~= "table" then
        return false
    end
    YeseMarketServer.SendSharedState(player, payload)
    YeseMarketServer.BroadcastSharedState(player, payload)
    return true
end

function YeseMarketServer.RequestAnimalCatalog(player, args)
    if requireAnimalAdmin(player) then
        sendAnimalCatalog(player, { ok = true })
    end
end

function YeseMarketServer.SaveAnimalCatalogEntry(player, args)
    if not requireAnimalAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    local seed = seedById(id)
    local price = validCatalogPrice(args.basePrice)
    if seed == nil or price == nil or type(args.enabled) ~= "boolean" then
        sendAnimalCatalog(player, { ok = false, errorKey = "AnimalCatalog_InvalidEntry", id = id })
        return
    end
    local data = YeseMarketServer.AnimalCatalogData()
    data.items[id] = canonicalRecord(seed, price, args.enabled)
    data.catalogVersion = data.catalogVersion + 1
    YeseMarketServer.Transmit(C.ANIMAL_CATALOG_KEY)
    sendAnimalCatalog(player, { ok = true, id = id })
    publishAnimalShared(player)
end

local BATCH_ANIMAL_CATALOG_LIMIT = 50

-- 批量动物目录：权限一次检查，逐行复用单条校验（id 必须在种子表内、
-- 价格范围、enabled 严格 bool），未下发字段保持不变；
-- 有变更才升 catalogVersion + Transmit + 广播，最后回一条汇总（客户端静默）。
function YeseMarketServer.BatchSaveAnimalCatalogEntries(player, args)
    if not requireAnimalAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local entries = type(args.entries) == "table" and args.entries or {}
    local data = YeseMarketServer.AnimalCatalogData()
    local saved = 0
    local failed = 0
    local changed = false
    local processed = 0
    for _, entry in ipairs(entries) do
        if processed >= BATCH_ANIMAL_CATALOG_LIMIT then
            -- 单命令上限 50 条，超出部分直接截断
            break
        end
        processed = processed + 1
        local ok = false
        if type(entry) == "table" then
            local id = YeseMarketServer.SafeTrimmedString(entry.id, 128)
            local seed = seedById(id)
            local current = seed ~= nil and YeseMarketServer.AnimalCatalogRecord(id) or nil
            if seed ~= nil and current ~= nil
                    and (entry.enabled == nil or type(entry.enabled) == "boolean") then
                local price = current.basePrice
                if entry.basePrice ~= nil then
                    price = validCatalogPrice(entry.basePrice)
                end
                -- enabled 默认沿用现状，显式下发时以补丁为准（false 也必须生效）
                local enabled = current.enabled == true
                if entry.enabled ~= nil then
                    enabled = entry.enabled == true
                end
                if price ~= nil then
                    local record = canonicalRecord(seed, price, enabled)
                    if not recordsEqual(current, record) then
                        data.items[id] = record
                        changed = true
                    end
                    ok = true
                end
            end
        end
        if ok then
            saved = saved + 1
        else
            failed = failed + 1
        end
    end

    if changed then
        data.catalogVersion = data.catalogVersion + 1
        YeseMarketServer.Transmit(C.ANIMAL_CATALOG_KEY)
        publishAnimalShared(player)
    end
    sendAnimalCatalog(player, { ok = failed == 0 })
    YeseMarketServer.Reply(player, "AnimalCatalogBatchResult", { tostring(saved), tostring(failed) }, { player = true })
end

function YeseMarketServer.ReplaceAnimalCatalogFromTransfer(records, catalogVersion)
    if type(records) ~= "table" then
        return false
    end
    local replacement = {}
    local count = 0
    for _, seed in ipairs(ANIMAL_SEED) do
        local raw = records[seed.id]
        local price = type(raw) == "table" and validCatalogPrice(raw.basePrice) or nil
        if price == nil or type(raw.enabled) ~= "boolean" then
            return false
        end
        replacement[seed.id] = canonicalRecord(seed, price, raw.enabled)
        count = count + 1
    end
    for id, _ in pairs(records) do
        if seedById(id) == nil then
            return false
        end
    end
    if count ~= #ANIMAL_SEED then
        return false
    end
    local data = YeseMarketServer.AnimalCatalogData()
    data.items = replacement
    data.schemaVersion = CATALOG_SCHEMA_VERSION
    data.catalogVersion = math.max(1, math.floor(tonumber(catalogVersion) or 0))
    return true
end

function YeseMarketServer.PublishAnimalCatalogTransfer(player)
    local ok = pcall(function()
        YeseMarketServer.Transmit(C.ANIMAL_CATALOG_KEY)
    end)
    if not ok then
        return false
    end
    if player ~= nil then
        sendAnimalCatalog(player, { ok = true })
        return publishAnimalShared(player)
    end
    return true
end

function YeseMarketServer.AnimalCatalogCanonicalRows()
    local rows = {}
    for _, seed in ipairs(ANIMAL_SEED) do
        table.insert(rows, {
            id = seed.id,
            species = seed.species,
            name = seed.name,
            age = seed.age,
            sex = seed.sex,
            animalType = seed.animalType,
            breed = seed.breed,
        })
    end
    return rows
end
YeseMarketServer.ValidAnimalCatalogPrice = validCatalogPrice
YeseMarketServer.RequireAnimalCatalogAdmin = requireAnimalAdmin

local function squareIsBlocked(square)
    if not square then
        return true
    end
    if square.isSolid then
        local ok, solid = pcall(function() return square:isSolid() end)
        if ok and solid then return true end
    end
    if square.isFree then
        local ok, free = pcall(function() return square:isFree(false) end)
        if ok and not free then return true end
    end
    return false
end

local function getSquare(x, y, z)
    if not getCell or not getCell() then
        return nil
    end
    local ok, square = pcall(function()
        return getCell():getGridSquare(x, y, z)
    end)
    if ok then
        return square
    end
    return nil
end

local function findAnimalSpawnSquare(player)
    local x = math.floor(player:getX())
    local y = math.floor(player:getY())
    local z = math.floor(player:getZ())

    for radius = 1, 5 do
        for ox = -radius, radius do
            for oy = -radius, radius do
                if math.abs(ox) == radius or math.abs(oy) == radius then
                    local square = getSquare(x + ox, y + oy, z)
                    if not squareIsBlocked(square) then
                        return square
                    end
                end
            end
        end
    end
    return nil
end

local function animalDefinitionAndBreed(animalType, breedName)
    if not AnimalDefinitions or not AnimalDefinitions.getDef then
        return nil, nil
    end
    local typeName = tostring(animalType or "")
    local breedKey = tostring(breedName or "")
    local animalDef = AnimalDefinitions.animals and AnimalDefinitions.animals[typeName]
    if not animalDef then
        return nil, nil
    end
    local okDef, def = pcall(function()
        return AnimalDefinitions.getDef(typeName)
    end)
    if not okDef or not def or not def.getBreedByName then
        return nil, nil
    end
    local okBreed, breed = pcall(function()
        return def:getBreedByName(breedKey)
    end)
    if okBreed and breed then
        return def, breed
    end
    return def, nil
end

-- 购买的动物必须是成年个体。原版 addAnimal 只把年龄设为 adef.minAge（刚脱离幼崽期），
-- 且 AnimalData.initSize() 末尾无条件 setSize(0.1)，spawn 出来的动物体型永远是最小值，
-- 这是"看起来刚断奶"的主因；setAgeDebug 内部会再次 getData():init() 把体型重置，
-- 所以必须先设年龄、再显式把体型/体重拉到该个体的基因上限（setSize/setWeight 自带 clamp）。
-- "成年"显示口径（IsoAnimal.getAgeText）：daysSurvived > minAge*2；
-- 可繁殖口径：daysSurvived >= getMinAgeForBaby()（含 ageToGrow 基因修正，逐只不同，可能比 minAge*2 还大），
-- 故取两者较大者 +1，保证既显示"成年"又立即可繁殖
local function makeAnimalAdult(spawned, animalType)
    local def = AnimalDefinitions and AnimalDefinitions.animals and AnimalDefinitions.animals[tostring(animalType or "")]
    if def and spawned.setAgeDebug then
        local minAge = tonumber(def.minAge) or 0
        local adultAge = minAge * 2
        local okGene, geneBabyAge = pcall(function()
            return spawned:getMinAgeForBaby()
        end)
        geneBabyAge = okGene and tonumber(geneBabyAge) or 0
        if geneBabyAge > adultAge then
            adultAge = geneBabyAge
        end
        if adultAge > 0 then
            spawned:setAgeDebug(adultAge + 1)
        end
    end
    local data = spawned:getData()
    if data then
        if data.setSize and data.getMaxSize then
            data:setSize(data:getMaxSize())
        end
        if data.setWeight and data.getMaxWeight then
            data:setWeight(data:getMaxWeight())
        end
    end
end

function YeseMarketServer.BuyAnimal(player, args)
    if not animalShopEnabled() then
        YeseMarketServer.Reply(player, "AnimalShopDisabled")
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local animal = YeseMarketServer.AnimalCatalogRecord(args.id)
    if not animal or animal.enabled ~= true or not YeseMarketServer.IsAnimalMarketActive(animal.id) then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end

    local price = validCatalogPrice(animal.basePrice)
    if price == nil then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end
    local _, breed = animalDefinitionAndBreed(animal.animalType, animal.breed)
    if not breed or not addAnimal then
        print(string.format("[YeseMarket][Animal] invalid animal definition type=%s breed=%s", tostring(animal.animalType), tostring(animal.breed)))
        YeseMarketServer.Reply(player, "AnimalSpawnFailed")
        return
    end

    local square = findAnimalSpawnSquare(player)
    if not square then
        YeseMarketServer.Reply(player, "AnimalSpawnFailed")
        return
    end

    if not YeseMarketServer.Pay(player, price) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end

    -- 拆成两段 pcall：addAnimal 抛错或返回 nil 说明实体没创建出来，直接退款是安全的；
    -- 但 addToWorld 抛错时实体已经创建，直接退款等于白送一只动物（复制口），
    -- 必须先尽力移除实体再退款；移除手段全不可用则不退款、打警告日志，
    -- 宁让玩家找管理员人工处理，也不开放复制口
    local ok, spawned = pcall(function()
        return addAnimal(getCell(), square:getX(), square:getY(), square:getZ(), tostring(animal.animalType), breed)
    end)
    if not ok or not spawned then
        print(string.format("[YeseMarket][Animal] spawn failed type=%s breed=%s err=%s", tostring(animal.animalType), tostring(animal.breed), tostring(spawned)))
        YeseMarketServer.AddCoins(player, price)
        YeseMarketServer.Reply(player, "AnimalSpawnFailed")
        return
    end

    -- Step 3 (P2-1 & P1-5): Verify spawned species/breed BEFORE adding to world, and stamp
    -- restart-persistent 10-minute purchase grace on native entity modData (gameplay remains buy -> manual claim).
    local okWorld, worldErr = pcall(function()
        spawned:setFemale(animal.sex == "female")
        makeAnimalAdult(spawned, animal.animalType)

        local actualType = spawned.getAnimalType and spawned:getAnimalType() or nil
        if type(actualType) ~= "string" or string.lower(actualType) ~= string.lower(tostring(animal.animalType or "")) then
            error("spawned animalType mismatch: got=" .. tostring(actualType) .. " expected=" .. tostring(animal.animalType))
        end
        local actualBreedObj = spawned.getBreed and spawned:getBreed() or nil
        local actualBreed = actualBreedObj and actualBreedObj.getName and actualBreedObj:getName() or nil
        if type(actualBreed) ~= "string" or string.lower(actualBreed) ~= string.lower(tostring(animal.breed or "")) then
            error("spawned breed mismatch: got=" .. tostring(actualBreed) .. " expected=" .. tostring(animal.breed))
        end

        if not spawned.getModData then
            error("spawned getModData unavailable for purchase grace")
        end
        local md = spawned:getModData()
        local nowMs = (MewrenAH and MewrenAH.nowMs and MewrenAH.nowMs())
            or (getTimestampMs and getTimestampMs()) or nil
        if type(md) ~= "table" or type(nowMs) ~= "number" or nowMs ~= nowMs or nowMs <= 0 or nowMs == math.huge then
            error("invalid purchase grace metadata or timestamp")
        end
        md.MewrenAH_PurchaseGrace = {
            untilMs = nowMs + PURCHASE_GRACE_MS,
            boughtAtMs = nowMs,
            buyer = player and player.getUsername and player:getUsername() or nil,
            itemId = animal.id,
        }

        spawned:addToWorld()
        if spawned.transmitModData then
            pcall(spawned.transmitModData, spawned)
        end
    end)
    if not okWorld then
        local removed = false
        if MewrenAH and MewrenAH.AnimalCleanup and MewrenAH.AnimalCleanup.removeAnimalVerified then
            local okV, resV = pcall(MewrenAH.AnimalCleanup.removeAnimalVerified, spawned, nil)
            if okV and resV == true then removed = true end
        end
        if not removed then
            local okId, onlineID = true, nil
            if spawned.getOnlineID then
                okId, onlineID = pcall(spawned.getOnlineID, spawned)
            end
            local attemptedRem = false
            if spawned.remove then
                attemptedRem = pcall(function() spawned:remove() end) or attemptedRem
            end
            if spawned.removeFromWorld then
                attemptedRem = pcall(function() spawned:removeFromWorld() end) or attemptedRem
            end
            if spawned.removeFromSquare then
                attemptedRem = pcall(function() spawned:removeFromSquare() end) or attemptedRem
            end
            if attemptedRem and okId and spawned.getCurrentSquare then
                local okSq, sqLeft = pcall(spawned.getCurrentSquare, spawned)
                local idLeft = false
                if onlineID ~= nil and onlineID ~= -1 then
                    if getAnimal == nil then
                        idLeft = true
                    else
                        local okG, reg = pcall(getAnimal, onlineID)
                        if not okG or reg == spawned then idLeft = true end
                    end
                end
                if okSq and sqLeft == nil and not idLeft then
                    removed = true
                end
            end
        end
        print(string.format("[YeseMarket][Animal] initialization failed type=%s breed=%s removed=%s err=%s", tostring(animal.animalType), tostring(animal.breed), tostring(removed), tostring(worldErr)))
        if removed then
            YeseMarketServer.AddCoins(player, price)
        else
            print("[YeseMarket][Animal] WARNING: spawned animal could not be removed after addToWorld failure; refund withheld, ask an admin to clean up manually")
        end
        YeseMarketServer.Reply(player, "AnimalSpawnFailed")
        return
    end

    YeseMarketServer.RecordMarketEvent("animal", player, animal.id, 1, price)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "animal", animal.id, 1, price, {
            labelKey = animal.name,
        })
    end
    YeseMarketServer.Reply(player, "AnimalBought", nil, { player = true, stats = true })
    YeseMarketServer.BroadcastStatsState(player)
end

require "MewrenTrading/animal_catalog_transfer"
